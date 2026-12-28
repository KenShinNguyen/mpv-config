local options = {
    enabled = true, max_height = 1080, resize_delay = 0.3,
    drop_guard = true, drop_threshold = 6, recovery_seconds = 30,
}
require("mp.options").read_options(options, "auto-quality")
local automatic = options.enabled
-- Shaders set by the last applied preset. Any other shader was added by the user.
local preset_shaders = {}
local applied, pending, last_drops, last_pos, stable
-- 0 = unrestricted, 1 = Balanced at most, 2 = Fast only.
local limit, recoveries = 0, 0

local function choose()
    if limit == 2 then return "Fast" end
    if limit == 1 then return "Balanced" end
    local video = mp.get_property_native("video-params")
    local osd = mp.get_property_native("osd-dimensions")
    if not video or not osd or not video.w or not video.h
        or video.w <= 0 or video.h <= 0 or not osd.w or not osd.h then
        return "Balanced"
    end
    local w, h = video.w, video.h
    if (video.rotate or 0) % 180 == 90 then w, h = h, w end
    local width = osd.w - (osd.ml or 0) - (osd.mr or 0)
    local height = osd.h - (osd.mt or 0) - (osd.mb or 0)
    if math.min(w, h) <= options.max_height and width > w and height > h then
        return "HighQuality"
    end
    return "Balanced"
end

local function reset_sample()
    last_drops, last_pos, stable = nil, nil, nil
end

local function publish()
    mp.set_property_native("user-data/mpv/render", {
        preset = applied, automatic = automatic, limited = limit > 0,
    })
end

local function shader_set(list)
    local set = {}
    for _, shader in ipairs(list) do set[shader] = true end
    return set
end

-- Presets clear glsl-shaders. With keep, put the user's shaders back, ahead of
-- the preset's so that denoise and deband still run before upscaling.
local function apply(name, keep)
    if applied == name then return end
    local before = mp.get_property_native("glsl-shaders") or {}
    if not mp.commandv("apply-profile", name) then return end
    applied = name
    local preset = mp.get_property_native("glsl-shaders") or {}
    local shaders = {}
    if keep then
        for _, shader in ipairs(before) do
            if not preset_shaders[shader] then table.insert(shaders, shader) end
        end
    end
    local user = shader_set(shaders)
    preset_shaders = {}
    for _, shader in ipairs(preset) do
        if not user[shader] then
            preset_shaders[shader] = true
            table.insert(shaders, shader)
        end
    end
    if next(user) then mp.set_property_native("glsl-shaders", shaders) end
    reset_sample()
    publish()
end

local function update()
    if pending then pending:kill(); pending = nil end
    if automatic then
        pending = mp.add_timeout(math.max(0, options.resize_delay), function()
            pending = nil
            if automatic then apply(choose(), true) end
        end)
    end
end

for _, name in ipairs({"Auto", "HighQuality", "Balanced", "Fast"}) do
    mp.add_key_binding(nil, name, function()
        automatic = name == "Auto"
        limit, recoveries, applied = 0, 0, nil
        reset_sample()
        update()
        if not automatic then apply(name) end
        mp.osd_message("Video: " .. name)
    end)
end

mp.observe_property("video-params", "native", update)
mp.observe_property("osd-dimensions", "native", update)
mp.register_event("file-loaded", function()
    limit, recoveries = 0, 0
    reset_sample()
    publish()
    update()
end)

if options.drop_guard then
    mp.register_event("seek", reset_sample)
    mp.add_periodic_timer(2, function()
        if not automatic or not applied or mp.get_property_native("pause")
            or mp.get_property_native("seeking") or mp.get_property_native("paused-for-cache")
            or mp.get_property_native("eof-reached") or not mp.get_property_native("video-params") then
            reset_sample()
            return
        end
        local pos = mp.get_property_number("time-pos")
        local drops = mp.get_property_number("frame-drop-count", 0)
            + mp.get_property_number("decoder-frame-drop-count", 0)
        local delta = last_drops and drops - last_drops
        local playing = pos and last_pos and pos > last_pos
        last_drops, last_pos = drops, pos
        if not delta or not playing or delta < 0 then stable = nil; return end
        if delta >= math.max(1, options.drop_threshold) and applied ~= "Fast" then
            limit = applied == "HighQuality" and 1 or 2
            apply(choose(), true)
            mp.osd_message("Auto: " .. applied .. " · rớt khung hình")
        elseif limit > 0 and delta == 0 then
            stable = stable or mp.get_time()
            -- Wait longer after each unsuccessful return to a higher preset.
            local wait = math.max(4, options.recovery_seconds) * 2 ^ math.min(recoveries, 2)
            if mp.get_time() - stable >= wait then
                limit, recoveries, stable = limit - 1, recoveries + 1, nil
                apply(choose(), true)
            end
        else
            stable = nil
        end
    end)
end
