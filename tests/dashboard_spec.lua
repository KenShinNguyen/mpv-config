local s = dofile("tests/playback_stub.lua")
local p = s.props
local overlay = {}
function overlay:update() self.shown = true end
function overlay:remove() self.shown = false end
function mp.create_osd_overlay(kind) assert(kind == "ass-events"); return overlay end
function mp.add_periodic_timer(interval, fn)
    assert(interval == 1 and not s.tick)
    s.tick = fn
    return {kill=function() s.tick=nil end}
end
p.height, p["container-fps"], p["video-format"] = 2160, 59.94, "vp9"
p["audio-codec-name"], p["hwdec-current"] = "opus", "videotoolbox"
p["track-list"] = {{type="audio", lang="eng", id=1}, {type="sub", lang="vie", id=7},
    {type="sub", lang="en-orig", id=21}}
p.aid, p.sid, p["secondary-sid"] = 1, 7, 21
p["sub-visibility"], p["secondary-sub-visibility"] = true, true
p["user-data/mpv/render"] = {preset="HighQuality", automatic=true}
p["user-data/mpv/reload"] = {attempts=1}
p["demuxer-via-network"], p["demuxer-cache-duration"], p["cache-speed"] = true, 38.2, 5350000
p["stream-open-filename"] = "https://rr1.googlevideo.com/videoplayback?sig=SECRET"
p["http-proxy"], p["user-data/http-ytproxy/route"] = "http://127.0.0.1:88", "adaptive"
p["osd-dimensions"] = {w=1280,h=720}
dofile("scripts/playback-dashboard.lua")
s.hook()
s.events["file-loaded"]()
assert(not s.tick and not overlay.shown)
s.keys.toggle()
assert(overlay.shown and s.tick)
for _, expected in ipairs({"VI + EN", "DASH  /  Adaptive", "42.8 Mb/s", "2160p", "0  /  1"}) do
    assert(overlay.data:find(expected, 1, true), expected)
end
assert(not overlay.data:find("SECRET"))
if arg[1] == "--dump" then print(overlay.data) end
p["video-format"], p["track-list"] = "{bad}", {}
p["osd-dimensions"] = {w=360,h=800}
p["http-proxy"] = ""
s.tick()
assert(overlay.res_x >= 403 and not overlay.data:find("bad") and overlay.data:find("Trực tiếp"))
s.events["end-file"]()
assert(not s.tick and not overlay.shown)
s.events["file-loaded"]()
assert(s.tick and overlay.shown)
s.keys.toggle()
assert(not s.tick and not overlay.shown)
