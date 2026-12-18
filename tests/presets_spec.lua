local s = dofile('tests/playback_stub.lua')
local p = s.props
dofile('scripts/pip.lua')
s.keys.toggle()
assert(s.last() == 'apply-profile pip')
s.keys.toggle()
assert(s.last() == 'apply-profile pip restore')

dofile('scripts/auto-quality.lua')
local function resize(w,h)
    p['osd-dimensions'] = { w=w, h=h }
    s.observers['osd-dimensions']()
end
p['video-params'] = {w=1280,h=720}
resize(1200,720)
resize(1920,1080)
s.fire(0.3)
assert(s.last() == 'apply-profile HighQuality')
resize(1920,1080)
p['osd-dimensions'].mt = 360
s.fire(0.3)
assert(s.last() == 'apply-profile Balanced')
resize(3840,2160)
s.keys.Fast()
assert(not s.timer)
resize(3840,2160)
assert(not s.timer and s.last() == 'apply-profile Fast')
s.keys.Auto()
s.fire(0.3)
assert(s.last() == 'apply-profile HighQuality')
p['video-params'] = {w=3840,h=2160}
resize(7680,4320)
s.fire(0.3)
assert(s.last() == 'apply-profile Balanced')
p['video-params'] = nil
s.events['file-loaded']()
s.fire(0.3)
assert(s.last() == 'apply-profile Balanced')

local function read(path)
    local file = assert(io.open(path))
    local data = file:read('*a')
    file:close()
    return data
end
for _, path in ipairs({'script-opts/quality-menu.conf','scripts/quality-menu.lua'}) do
    assert(read(path):find('height<=?4320]',1,true))
end
local _, count = read('profiles.conf'):gsub('af%-add=@downmix:', '')
assert(count == 2 and read('input.conf'):find('af remove @downmix',1,true))
print('presets_spec: OK')
