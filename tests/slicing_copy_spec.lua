-- Kiem tra slicing_copy.lua: bam "cat" khi chua dat du A va B thi phai bao
-- cho nguoi dung, khong duoc nem loi Lua va khong duoc goi ffmpeg.
--
-- Chay: python3 tools/check-tests.py   (hoac: luajit tests/slicing_copy_spec.lua)

local here = arg[0]:match('^(.*)[/\\][^/\\]*$') or '.'
package.path = here .. '/?.lua;' .. package.path
local stub = require('mpv_stub')
local mp = stub.mp

local pass, fail = 0, 0
local function check(name, ok, detail)
    if ok then pass = pass + 1 else
        fail = fail + 1
        io.write(string.format('  SAI: %s\n       %s\n', name, tostring(detail)))
    end
end

local bindings, osd = {}, {}
function mp.add_key_binding(_, name, fn) bindings[name] = fn end
function mp.osd_message(s) osd[#osd + 1] = s end
-- thu muc dich da ton tai, de script khong tao thu muc luc nap
stub.mp.utils.file_info = function() return {is_dir = true} end

dofile(here .. '/../scripts/slicing_copy.lua')
local cut = bindings.startcutting
check('co binding startcutting', cut ~= nil, 'khong thay binding')

local function run(a, b)
    stub.reset(); osd = {}
    stub.props = {path = '/video.mkv', ['stream-open-filename'] = '/video.mkv',
                  filename = 'video.mkv', ['ab-loop-a'] = a, ['ab-loop-b'] = b}
    local ok, err = pcall(cut)
    return ok, err, osd[#osd] or '', #stub.spawned
end

local ok, err, said, spawned = run('no', 'no')
check('thieu A: khong loi Lua', ok, err)
check('thieu A: bao dat A', said:find('A') ~= nil, said)
check('thieu A: khong chay ffmpeg', spawned == 0, spawned)

ok, err, said, spawned = run('10', 'no')
check('thieu B: khong loi Lua', ok, err)
check('thieu B: bao dat B', said:find('B') ~= nil, said)
check('thieu B: khong chay ffmpeg', spawned == 0, spawned)

ok, err, said, spawned = run('20', '10')
check('B truoc A: khong loi Lua', ok, err)
check('B truoc A: khong chay ffmpeg', spawned == 0, spawned)

io.write(string.format('slicing_copy_spec: %d pass, %d fail\n', pass, fail))
os.exit(fail == 0 and 0 or 1)
