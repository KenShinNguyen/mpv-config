local s = dofile('tests/playback_stub.lua')
local p, e = s.props, s.events
dofile('scripts/reload.lua')
local function start(id, online, duration)
    p['playlist-pos'], p['playlist/0/id'] = 0, id
    p['demuxer-via-network'], p.duration = online, duration
    p['time-pos'], p['paused-for-cache'], p.pause = 12, false, false
    e['start-file']({playlist_entry_id = id})
    e['file-loaded']()
end
local function stall()
    p['paused-for-cache'] = true
    s.tick()
    s.now = s.now + 11
    s.tick()
end
local function retry(delay)
    stall()
    s.fire(delay)
    assert(s.last() == 'playlist-play-index current')
    e['end-file']({reason='stop'})
end
start(1, false, 100)
stall()
assert(not s.timer)
s.keys.reload_resume()
start(1, false, 100)
assert(s.last() == 'seek 12 absolute+exact')
start(2, true)
retry(2)
start(2, true)
assert(s.last() == 'playlist-play-index current') -- live
start(3, true, 100)
stall()
p.pause = true
s.observers.pause(nil, true)
assert(not s.timer)
start(4, true, 100)
stall()
p['playlist/0/id'] = 5
s.observers['playlist-pos']()
assert(not s.timer)
start(5, true, 100)
stall()
p['paused-for-cache'] = false
s.fire(2)
assert(#s.commands == 3)
for _, delay in ipairs({2, 5, 10}) do
    retry(delay)
    start(5, true, 100)
    assert(s.last() == 'seek 12 absolute+exact')
end
stall()
assert(not s.timer and s.message:find('Không thể'))
p['paused-for-cache'] = false
for i=1,33 do
    s.now, p['time-pos'] = s.now + 1, 12 + i
    s.tick()
end
retry(2)
e['start-file']({playlist_entry_id=5})
e['end-file']({reason='error'})
local hook = {defer=function(self) self.waiting=true end, cont=function(self) self.waiting=false end}
s.hook(hook)
assert(hook.waiting)
s.fire(5)
assert(not hook.waiting)
start(5, true, 100)
assert(s.last() == 'seek 45 absolute+exact')
e['end-file']({reason='eof'})
s.hook(hook)
assert(not s.timer)
start(6, true, 120)
p['track-list'] = {{type='sub', id=5, ['external-filename']='local.vtt'}}
p.sid = 5
retry(2)
p['track-list'], p.sid = {}, nil
local command = mp.commandv
function mp.commandv(name, ...)
    if name == 'sub-add' then
        assert((...) == 'local.vtt')
        p['track-list'] = {{type='sub', id=8, ['external-filename']='local.vtt'}}
    end
    return command(name, ...)
end
function mp.set_property_number(name, value) p[name] = value end
start(6, true, 120)
assert(p.sid == 8)
p['track-list'] = {}
local status = 'user-data/mpv/reload'
start(7, true, 100)
p.height = 2160
retry(2)
start(7, true, 100)
assert(p[status].attempts == 1 and p[status].height == 1440 and p[status].id == 7)
p.height = 1440
retry(5)
start(7, true, 100)
assert(p[status].height == 1080)
s.keys.reload_resume()
assert(p[status].attempts == 0 and not p[status].height)
start(8, true)
retry(2)
assert(not p[status].height)
print('reload_spec: OK')
