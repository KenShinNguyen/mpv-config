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

-- Auto keeps shaders the user added. Preset buttons clear them.
local presets = {HighQuality={'ravu','cfl'}, Balanced={}, Fast={}}
local record = s.mp.commandv
function s.mp.commandv(command, name)
    if command == 'apply-profile' then p['glsl-shaders'] = {unpack(presets[name])} end
    return record(command, name)
end
local function shaders(expected)
    local actual = table.concat(p['glsl-shaders'], ' ')
    assert(actual == expected, actual)
end
local function show(w, h)
    p['video-params'] = {w=1280,h=720}
    resize(w, h)
    s.fire(0.3)
end
s.keys.Balanced()
s.keys.Auto()
s.fire(0.3)
p['glsl-shaders'] = {'deband', 'cfl'}
show(1920,1080)
shaders('deband cfl ravu')
table.insert(p['glsl-shaders'], 'grain')
show(1280,720)
shaders('deband cfl grain')
p['glsl-shaders'] = {}
show(1920,1080)
shaders('ravu cfl')
table.insert(p['glsl-shaders'], 'grain')
s.keys.Fast()
shaders('')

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
