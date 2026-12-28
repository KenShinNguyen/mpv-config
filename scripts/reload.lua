-- Smart Streaming. Replay the same playlist ID so per-entry options survive.
local options = {
    enabled = true,
    max_retries = 3,
    lower_on_stall = true,
    retry_delays = "2,5,10",
    stable_seconds = 30,
    paused_for_cache_timer_enabled = true,
    paused_for_cache_timer_interval = 1,
    paused_for_cache_timer_timeout = 10,
    demuxer_cache_timer_enabled = true,
    demuxer_cache_timer_interval = 2,
    demuxer_cache_timer_timeout = 20,
    reload_key_binding = "Ctrl+r",
}
require("mp.options").read_options(options, "reload")
local delays = {}
for part in options.retry_delays:gmatch("[^,]+") do
    local delay = tonumber(part)
    if delay and delay > 0 then table.insert(delays, delay) end
end
if #delays == 0 then delays = {2, 5, 10} end
local limit = math.max(0, math.floor(options.max_retries))
local state, timer, held_hook

local function current_id()
    local pos = mp.get_property_number("playlist-pos", -1)
    return pos >= 0 and mp.get_property_number("playlist/" .. pos .. "/id") or nil
end

local function cancel()
    if timer then timer:kill(); timer = nil end
    if held_hook then
        local hook = held_hook
        held_hook = nil
        hook:cont()
    end
end

local function remember_position()
    local duration = mp.get_property_number("duration")
    local pos = mp.get_property_number("time-pos")
    if duration and duration > 0 and pos and pos >= 0 then
        state.position = pos
    end
end

-- Subtitles added interactively (including ytsub) are not playlist options.
-- Keep only local files. Online tracks get fresh URLs from ytdl_hook.
local function local_subtitles()
    local subs = {}
    for _, track in ipairs(mp.get_property_native("track-list", {})) do
        local path = track["external-filename"]
        if track.type == "sub" and path and not path:find("://", 1, true) then
            for _, prop in ipairs({"sid", "secondary-sid"}) do
                if mp.get_property_number(prop) == track.id then subs[prop] = path end
            end
        end
    end
    return subs
end

local function restore_subtitles(subs)
    for prop, path in pairs(subs or {}) do
        local function find_track()
            for _, track in ipairs(mp.get_property_native("track-list", {})) do
                if track.type == "sub" and track["external-filename"] == path then
                    return track.id
                end
            end
        end
        local id = find_track()
        if not id and mp.commandv("sub-add", path, "auto") then id = find_track() end
        if id then mp.set_property_number(prop, id) end
    end
end

local function replay()
    if not state or state.id ~= current_id() or state.replaying then return end
    if state.loaded then
        remember_position()
        state.subs = local_subtitles()
    end
    state.replaying = true
    if not mp.commandv("playlist-play-index", "current") then
        state.replaying = false
        mp.osd_message("Không thể tải lại video")
    end
end

local function paused()
    return mp.get_property_bool("pause", false)
end

local function publish()
    mp.set_property_native("user-data/mpv/reload", {
        id = state.id, attempts = state.attempts, height = state.height,
    })
end

-- Offer a lower tier only for an automatic replay of a stalled VOD.
-- The YouTube selector checks the playlist id and explicit format overrides.
local function lower_height()
    if not options.lower_on_stall or (mp.get_property_number("duration") or 0) <= 0 then return end
    local height = mp.get_property_number("height", 0)
    for _, tier in ipairs({1440, 1080, 720, 480}) do
        if tier < height then
            state.height = math.min(tier, state.height or tier)
            return
        end
    end
end

local function retry(hook)
    if timer or not options.enabled or not state.online or paused()
        or state.replaying or state.id ~= current_id() then return end
    if state.attempts >= limit then
        if not state.warned then
            mp.osd_message("Không thể kết nối lại sau " .. limit .. " lần thử.", 5)
            mp.msg.warn("Đã hết số lần thử lại stream")
            state.warned = true
        end
        return
    end
    local attempt = state.attempts + 1
    local delay = delays[math.min(attempt, #delays)]
    mp.osd_message(("Kết nối lại %d/%d sau %g giây"):format(attempt, limit, delay), delay)
    if hook then
        hook:defer()
        held_hook = hook
    end
    local pending = state
    timer = mp.add_timeout(delay, function()
        timer = nil
        if pending == state and state.id == current_id() and not paused()
            and (hook or (mp.get_property_bool("paused-for-cache") and
                not mp.get_property_bool("eof-reached"))) then
            state.attempts = attempt
            if not hook then lower_height() end
            publish()
            replay()
        end
        cancel()
    end)
end

mp.register_event("start-file", function(event)
    cancel()
    local id = event.playlist_entry_id or current_id()
    if not id then state = nil; return end
    local previous = state and state.id == id and state.replaying and state
    state = {
        id = id, attempts = previous and previous.attempts or 0,
        height = previous and previous.height or nil,
        subs = previous and previous.subs or nil,
        position = previous and previous.position or nil,
        online = previous and previous.online or false,
    }
    publish()
end)

mp.register_event("file-loaded", function()
    if not state then return end
    state.loaded = true
    restore_subtitles(state.subs)
    state.online = mp.get_property_bool("demuxer-via-network", false)
    if state.position and (mp.get_property_number("duration") or 0) > 0 then
        mp.commandv("seek", state.position, "absolute+exact")
    else
        state.position = nil
    end
end)

mp.add_hook("on_unload", 50, function()
    if state and state.online and state.loaded and not state.replaying then
        remember_position()
        state.subs = local_subtitles()
    end
end)

mp.register_event("end-file", function(event)
    cancel()
    if not state then return end
    state.loaded = false
    state.failed = event.reason == "error" and not state.replaying
end)

-- Hold automatic playlist advance only for a failed, previously online stream.
mp.add_hook("on_after_end_file", 50, function(hook)
    if state and state.failed then retry(hook) end
end)

mp.observe_property("playlist-pos", "number", function()
    if state and current_id() ~= state.id then cancel() end
end)
mp.observe_property("pause", "bool", function(_, value)
    if value then cancel() end
end)

local function tick()
    if not state or not state.loaded or state.replaying or not state.online then return end
    local now = mp.get_time()
    local pos = mp.get_property_number("time-pos")
    local cache = mp.get_property_number("demuxer-cache-time")
    if cache ~= state.cache then state.cache, state.changed = cache, now end
    if paused() or mp.get_property_bool("eof-reached") or mp.get_property_bool("seeking") then
        state.stable, state.stalled, state.changed = nil, nil, now
        cancel()
        return
    end
    remember_position()
    if mp.get_property_bool("paused-for-cache") then
        state.stable = nil
        state.stalled = state.stalled or now
        local stuck = options.demuxer_cache_timer_enabled and state.changed
            and now - state.changed >= options.demuxer_cache_timer_timeout
        if stuck or (options.paused_for_cache_timer_enabled
            and now - state.stalled >= options.paused_for_cache_timer_timeout) then
            retry()
        end
    else
        cancel()
        state.stalled = nil
        if pos and state.last and pos > state.last then
            state.stable = state.stable or now
            if state.attempts > 0 and now - state.stable >= options.stable_seconds then
                state.attempts, state.warned, state.height = 0, false, nil
                publish()
            end
        else
            state.stable = nil
        end
    end
    state.last = pos
end

if options.enabled then
    mp.add_periodic_timer(math.max(0.1, math.min(options.paused_for_cache_timer_interval,
        options.demuxer_cache_timer_interval)), tick)
end

if options.reload_key_binding ~= "" then
    mp.add_key_binding(options.reload_key_binding, "reload_resume", function()
        if state then
            state.attempts, state.warned, state.height = 0, false, nil
            publish()
            replay()
            cancel()
        end
    end)
end
