local s = dofile('tests/playback_stub.lua')
local p = s.props
dofile('scripts/pip.lua')
s.keys.toggle()
assert(s.last() == 'apply-profile pip')
-- Geometry is applied again after the window has shrunk.
p.geometry = '100%:100%'
local set, log = s.mp.set_property, {}
function s.mp.set_property(k, v) log[#log + 1] = k .. '=' .. v; set(k, v) end
s.fire(0.3)
assert(table.concat(log, ' ') == 'geometry= geometry=100%:100%', table.concat(log, ' '))
s.keys.toggle()
assert(s.last() == 'apply-profile pip restore')
-- Leaving PiP early must not move the restored window.
s.keys.toggle()
s.keys.toggle()
assert(not s.timer and #log == 2)
s.mp.set_property = set

mp.options.read_options = function(o) o.drop_guard = true end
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

-- Ignore seeks, reduce in steps, recover after smooth playback, respect manual picks.
p['video-params'] = {w=1280,h=720}
resize(1920,1080)
s.fire(0.3)
p['time-pos'] = 2
s.tick()
p['frame-drop-count'] = 10
s.events.seek()
s.tick()
assert(s.last() == 'apply-profile HighQuality')
p['time-pos'] = 4
p['frame-drop-count'] = 16
s.tick()
assert(s.last() == 'apply-profile Balanced')
resize(1920,1080)
s.fire(0.3)
assert(s.last() == 'apply-profile Balanced')
s.tick()
p['time-pos'], p['frame-drop-count'] = 6, 25
s.tick()
assert(s.last() == 'apply-profile Fast')
s.tick()
p['time-pos'] = 8
s.tick()
s.now, p['time-pos'] = s.now + 31, 39
s.tick()
assert(s.last() == 'apply-profile Balanced')
assert(p['user-data/mpv/render'].limited)
s.events['file-loaded']()
s.fire(0.3)
assert(s.last() == 'apply-profile HighQuality')
s.keys.HighQuality()
s.tick()
p['frame-drop-count'] = 30
s.tick()
assert(s.last() == 'apply-profile HighQuality')

-- Auto keeps shaders the user added. Preset buttons clear them.
p["video-params"] = {w=1280,h=720}
resize(1280,720)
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
