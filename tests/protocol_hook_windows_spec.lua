-- Kiem tra protocol_hook tren Windows cai thuong (cau hinh o %APPDATA%\mpv).
--
-- O ban cai thuong, thu muc cau hinh KHONG chua mpv.exe. Truoc day link
-- mpv://mpvy/<YouTube> mo mot tien trinh thu hai tai <thu muc cau hinh>/mpv.exe,
-- nen khong mo duoc gi. Gio link YouTube duoc phat ngay trong tien trinh hien
-- tai (dat stream-open-filename de ytdl_hook cua mpv xu ly).
--
-- Kiem tra them: log muc info khong duoc chua URL (link da ky co IP).
--
-- Chay: python3 tools/check-tests.py   (hoac: luajit tests/protocol_hook_windows_spec.lua)

local here = arg[0]:match('^(.*)[/\\][^/\\]*$') or '.'
package.path = here .. '/?.lua;' .. package.path
local stub = require('mpv_stub')
local mp = stub.mp

local pass, fail = 0, 0
local function check(name, ok, detail)
    if ok then
        pass = pass + 1
        io.write('  ok    ', name, '\n')
    else
        fail = fail + 1
        io.write('  FAIL  ', name, '\n')
        if detail then io.write('        ', tostring(detail), '\n') end
    end
end

local function b64url(data)
    local b = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
    local s = ((data:gsub('.', function(x)
        local r, byte = '', x:byte()
        for i = 8, 1, -1 do r = r .. (byte % 2 ^ i - byte % 2 ^ (i - 1) > 0 and '1' or '0') end
        return r
    end) .. '0000'):gsub('%d%d%d?%d?%d?%d?', function(x)
        if #x < 6 then return '' end
        local c = 0
        for i = 1, 6 do c = c + (x:sub(i, i) == '1' and 2 ^ (6 - i) or 0) end
        return b:sub(c + 1, c + 1)
    end) .. ({ '', '==', '=' })[#data % 3 + 1])
    return (s:gsub('/', '_'):gsub('%+', '-'))
end

-- Windows: getOS() doan tu package.cpath (duoi .dll). Thu muc cau hinh cua
-- ban cai thuong, nhu mpv tra ve cho ~~home/.
local APPDATA = 'C:\\Users\\An\\AppData\\Roaming/mpv/'
package.cpath = 'C:\\mpv\\?.dll'
local real_command_native = mp.command_native
function mp.command_native(t)
    if t[1] == 'expand-path' then return APPDATA end
    return real_command_native(t)
end

-- Ghi lai log muc info de kiem tra khong lo URL.
local info_log = {}
stub.mp.msg.info = function(...)
    local parts = {}
    for i = 1, select('#', ...) do parts[#parts + 1] = tostring(select(i, ...)) end
    info_log[#info_log + 1] = table.concat(parts, ' ')
end

_G.print = function() end
dofile(here .. '/../scripts/protocol_hook.lua')
assert(stub.hook, 'protocol_hook chua dang ky on_load hook')

local function dispatch(action, rawurl)
    stub.reset()
    info_log = {}
    local u = 'mpv://' .. action .. '/' .. b64url(rawurl)
    stub.props['stream-open-filename'] = u
    stub.hook()
    return stub.spawned
end

local function joined(t)
    local out = {}
    for _, v in ipairs(t) do
        out[#out + 1] = type(v) == 'table' and table.concat(v, ' ') or tostring(v)
    end
    return table.concat(out, ' | ')
end

io.write('== mpvy + YouTube: phat ngay trong tien trinh nay ==\n')
local YT = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s'
local spawned = dispatch('mpvy', YT)
local mpv_exe = false
for _, argv in ipairs(spawned) do
    if tostring(argv[1]):lower():find('mpv%.exe$') then mpv_exe = true end
end
check('khong mo mpv.exe thu hai', not mpv_exe, joined(spawned))
check('stream-open-filename = URL YouTube', stub.props['stream-open-filename'] == YT,
      tostring(stub.props['stream-open-filename']))
check('khong bi tu choi', #stub.rejected == 0, joined(stub.rejected))

io.write('== Log muc info khong chua URL ==\n')
for _, action in ipairs({ 'stream', 'ytdl', 'mpvy' }) do
    dispatch(action, 'https://example.com/video?token=SECRET123')
    local leaked = false
    for _, line in ipairs(info_log) do
        if line:find('SECRET123', 1, true) then leaked = true end
    end
    check(action .. ': info log khong co URL', not leaked, table.concat(info_log, ' | '))
end

io.write(string.format('\nprotocol_hook_windows_spec: %d pass, %d fail\n', pass, fail))
os.exit(fail == 0 and 0 or 1)
