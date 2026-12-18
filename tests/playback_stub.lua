-- Controllable clock and callbacks for playback scripts.
local stub = dofile('tests/mpv_stub.lua')
local mp = stub.mp
stub.events, stub.keys, stub.observers, stub.commands = {}, {}, {}, {}
stub.now = 0
function mp.register_event(name, fn) stub.events[name] = fn end
function mp.observe_property(name, _, fn) stub.observers[name] = fn end
function mp.add_key_binding(_, name, fn) stub.keys[name] = fn end
function mp.commandv(...)
    table.insert(stub.commands, {...})
    return true
end
function mp.osd_message(text) stub.message = text end
function mp.get_time() return stub.now end
function mp.add_periodic_timer(_, fn) stub.tick = fn end
function mp.add_timeout(seconds, fn)
    assert(not stub.timer, 'overlapping timers')
    local timer = { seconds = seconds, fn = fn }
    function timer:kill() stub.timer = nil end
    stub.timer = timer
    return timer
end
function stub.fire(seconds)
    local timer = assert(stub.timer)
    assert(timer.seconds == seconds, tostring(timer.seconds))
    stub.now = stub.now + seconds
    stub.timer = nil
    timer.fn()
end
function stub.last()
    return table.concat(stub.commands[#stub.commands], ' ')
end
return stub
