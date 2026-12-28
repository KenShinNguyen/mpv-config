-- Live playback panel. Use only technical properties, never URLs, headers or titles.
local options = { interval = 1, scale = 1 }
require("mp.options").read_options(options, "playback-dashboard")
local overlay = mp.create_osd_overlay("ass-events")
local enabled, timer, transport
local native, number = mp.get_property_native, mp.get_property_number
local ink, muted, aqua, gold = "F6F5F0", "C1B5A3", "C8E55B", "72C7FF"

local function token(value, fallback)
    -- Dynamic text in the ASS overlay is restricted to short identifiers.
    return type(value) == "string" and value:match("^[%w%.%-_]+$") and value:sub(1, 16) or fallback
end

local function tracks()
    local langs = {audio={}, sub={}}
    for _, t in ipairs(native("track-list", {})) do
        if langs[t.type] and t.id then
            local lang = token(t.lang, "?"):lower():match("^[a-z]+") or "?"
            langs[t.type][t.id] = ({vie="VI", eng="EN"})[lang] or lang:upper()
        end
    end
    local audio = langs.audio[number("aid")] or "—"
    local sub = native("sub-visibility") and langs.sub[number("sid")]
    local second = native("secondary-sub-visibility") and langs.sub[number("secondary-sid")]
    return audio, sub and second and sub .. " + " .. second or sub or second or "—"
end

local function connection()
    if not native("demuxer-via-network") then return "Tệp cục bộ" end
    local route = native("user-data/http-ytproxy/route")
    local proxy = mp.get_property("http-proxy", "") ~= ""
    local label = proxy and ({adaptive="Adaptive", fixed="Proxy", prefetch="Prefetch"})[route]
    return (transport or "Stream") .. "  /  " .. (label or (proxy and "Proxy" or "Trực tiếp"))
end

local function draw()
    if not enabled or native("idle-active") then return end
    local d = native("osd-dimensions", {})
    local ratio = d.h and d.h > 0 and (d.w or 0) / d.h or 16/9
    overlay.res_y = math.floor(math.max(720 / math.max(0.7, math.min(1.6, options.scale)),
                                       404 / math.max(ratio, 0.25)))
    overlay.res_x = math.floor(overlay.res_y * ratio)
    local lines = {}
    local function box(x,y,w,h,color,alpha)
        lines[#lines+1] = ("{\\an7\\pos(%d,%d)\\bord0\\shad0\\1c&H%s&\\1a&H%s&\\p1}m 0 0 l %d 0 %d %d 0 %d{\\p0}")
            :format(x,y,color,alpha or "00",w,w,h,h)
    end
    local function text(x,y,content,color,size,right)
        lines[#lines+1] = ("{\\an%d\\pos(%d,%d)\\bord0\\shad0\\fnOpen Sans\\fs%d\\1c&H%s&}%s")
            :format(right and 6 or 4,x,y,size or 18,color or ink,content)
    end
    local waiting = native("paused-for-cache")
    local status = native("pause") and "TẠM DỪNG" or waiting and "ĐANG ĐỆM" or "ĐANG PHÁT"
    box(20,20,364,296,"201811","14")
    box(20,20,4,296,waiting and gold or aqua)
    text(40,46,"MPV   /   F9",muted,16)
    text(364,46,status,waiting and gold or aqua,15,true)
    box(40,68,324,1,"564838")
    local audio, subs = tracks()
    local codec = token(mp.get_property("video-format"), "—")
    local hw = token(mp.get_property("hwdec-current"), "no")
    local height, fps = number("height"), number("container-fps")
    local video = height and (height .. "p  " .. (fps and ("%.1f fps"):format(fps) or "")) or "—"
    local render = native("user-data/mpv/render", {})
    local preset = token(render.preset, "—")
    if render.automatic then preset = "Auto  /  " .. preset end
    local reload = native("user-data/mpv/reload", {})
    local drops = number("frame-drop-count",0) + number("decoder-frame-drop-count",0)
    local cache, speed = number("demuxer-cache-duration"), number("cache-speed")
    local rows = {
        {"Video",video},
        {"Giải mã",codec .. "  /  " .. (hw == "no" and "CPU" or hw)},
        {"Âm thanh",audio .. "  /  " .. token(mp.get_property("audio-codec-name"), "—")},
        {"Phụ đề",subs},
        {"Hiển thị",preset,render.limited and gold},
        {"Kết nối",connection()},
        {"Bộ đệm",cache and ("%.1f s"):format(cache) .. (speed and ("  /  %.1f Mb/s"):format(speed*8/1e6) or "") or "—"},
        {"Rớt khung  /  Thử lại",("%d  /  %d"):format(drops, reload.attempts or 0),drops > 0 and gold},
    }
    for i, row in ipairs(rows) do
        text(40,61+i*29,row[1],muted,17)
        text(364,61+i*29,row[2],row[3] or ink,18,true)
    end
    overlay.data = table.concat(lines, "\n")
    overlay:update()
end

mp.add_hook("on_load", 15, function()
    local stream = mp.get_property("stream-open-filename", "")
    transport = nil
    if stream:find("%.m3u8") or stream:find("/api/manifest/hls",1,true) then
        transport = "HLS"
    elseif stream:find("%.googlevideo%.com/videoplayback%?") then
        transport = "DASH"
    end
end)

local function stop()
    if timer then timer:kill(); timer = nil end
    overlay:remove()
end

local function start()
    if enabled and not timer and not native("idle-active") then
        draw()
        timer = mp.add_periodic_timer(math.max(0.25, options.interval), draw)
    end
end

mp.add_key_binding(nil, "toggle", function()
    enabled = not enabled
    if enabled then start() else stop() end
end)
mp.register_event("file-loaded", start)
mp.register_event("end-file", stop)
