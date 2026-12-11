-- Kiem tra protocol_hook tren Windows: tim dung chuong trinh ngoai o ca ban
-- cai thuong lan ban portable.
--
-- Ban cai thuong: cau hinh o %APPDATA%\mpv, mpv.exe o Program Files, yt-dlp /
-- streamlink / curl nam trong PATH. Truoc day script tim moi thu trong thu
-- muc cau hinh (vd. AppData\Roaming/mpv//mpv.exe) nen khong chay duoc gi.
-- Ban portable (D:\mpv\portable_config, cong cu de canh mpv.exe) phai giu
-- nguyen hanh vi cu.
--
-- Kiem tra them: mpvy + YouTube phat ngay trong tien trinh nay, va log muc
-- info khong chua URL (link da ky co IP).
--
-- Chay: python3 tools/check-tests.py   (hoac: luajit tests/protocol_hook_windows_spec.lua)

local here = arg[0]:match('^(.*)[/\\][^/\\]*$') or '.'
package.path = here .. '/?.lua;' .. package.path
local stub = require('mpv_stub')
local mp = stub.mp
local utils = require('mp.utils')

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

-- Windows: getOS() doan tu package.cpath (duoi .dll).
package.cpath = 'C:\\mpv\\?.dll'

local env = {}
local real_getenv = os.getenv
os.getenv = function(k) if env[k] ~= nil then return env[k] end return real_getenv(k) end

local paths, files = {}, {}
local real_command_native = mp.command_native
function mp.command_native(t)
    if t[1] == 'expand-path' then return paths[t[2]] or t[2] end
    return real_command_native(t)
end
utils.file_info = function(p)
    if files[p] then return {is_file = true, is_dir = false} end
    return nil
end

-- Ghi lai log muc info de kiem tra khong lo URL.
local info_log = {}
stub.mp.msg.info = function(...)
    local parts = {}
    for i = 1, select('#', ...) do parts[#parts + 1] = tostring(select(i, ...)) end
    info_log[#info_log + 1] = table.concat(parts, ' ')
end

_G.print = function() end

-- Nap script voi mot bo cuc cai dat. cwd/thu muc duoc tinh luc nap script.
local function install(home, exe_dir, present, userprofile)
    paths = {['~~home/'] = home, ['~~exe_dir/'] = exe_dir}
    files = {}
    for _, f in ipairs(present) do files[f] = true end
    env = {USERPROFILE = userprofile}
    stub.hook = nil
    dofile(here .. '/../scripts/protocol_hook.lua')
    assert(stub.hook, 'protocol_hook chua dang ky on_load hook')
end

local function dispatch(action, rawurl)
    stub.reset()
    info_log = {}
    stub.props['stream-open-filename'] = 'mpv://' .. action .. '/' .. b64url(rawurl)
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

local function has(argv, value)
    for _, a in ipairs(argv or {}) do if a == value then return true end end
    return false
end

local function after(argv, flag)
    for i, a in ipairs(argv or {}) do if a == flag then return argv[i + 1] end end
    return nil
end

local YT = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s'
local SITE = 'https://example.com/video/123'

-- ===================== Ban cai thuong =====================
local PF = 'C:\\Program Files\\mpv'
install('C:\\Users\\An\\AppData\\Roaming/mpv/', PF .. '/', { PF .. '/mpv.exe' }, 'C:\\Users\\An')

io.write('== Cai thuong: mpvy + YouTube phat ngay trong tien trinh nay ==\n')
local spawned = dispatch('mpvy', YT)
check('khong spawn gi', #spawned == 0, joined(spawned))
check('stream-open-filename = URL YouTube', stub.props['stream-open-filename'] == YT,
      tostring(stub.props['stream-open-filename']))

io.write('== Cai thuong: mpvy + site khac ==\n')
spawned = dispatch('mpvy', SITE)
check('yt-dlp lay tu PATH', spawned[1] and spawned[1][1] == 'yt-dlp', joined(spawned))
check('mpv la mpv.exe canh chuong trinh dang chay',
      spawned[2] and spawned[2][1] == PF .. '/mpv.exe', joined(spawned))

io.write('== Cai thuong: stream (streamlink) ==\n')
spawned = dispatch('stream', SITE)
check('streamlink lay tu PATH', spawned[1] and spawned[1][1] == 'streamlink', joined(spawned))
local has_config = false
for _, a in ipairs(spawned[1] or {}) do if a:find('^%-%-config=') then has_config = true end end
check('khong truyen --config toi file khong ton tai', not has_config, joined(spawned))

io.write('== Cai thuong: ytdl (tai ve) ==\n')
spawned = dispatch('ytdl', SITE)
check('yt-dlp lay tu PATH', spawned[1] and spawned[1][1] == 'yt-dlp', joined(spawned))
check('luu vao Downloads, khong vao Program Files',
      after(spawned[1], '-P') == 'C:\\Users\\An/Downloads', joined(spawned))

io.write('== Cai thuong: khong con duong dan .exe nao trong thu muc cau hinh ==\n')
for _, action in ipairs({ 'mpvy', 'stream', 'ytdl', 'ytdla' }) do
    local bad = false
    for _, argv in ipairs(dispatch(action, SITE)) do
        if tostring(argv[1]):find('AppData', 1, true) then bad = true end
    end
    check(action .. ': khong goi chuong trinh trong AppData', not bad, joined(stub.spawned))
end

io.write('== Log muc info khong chua URL ==\n')
for _, action in ipairs({ 'stream', 'ytdl', 'mpvy' }) do
    dispatch(action, 'https://example.com/video?token=SECRET123')
    local leaked = false
    for _, line in ipairs(info_log) do
        if line:find('SECRET123', 1, true) then leaked = true end
    end
    check(action .. ': info log khong co URL', not leaked, table.concat(info_log, ' | '))
end

-- ===================== Ban portable (giu nguyen hanh vi cu) =====================
local D = 'D:\\mpv'
install(D .. '/portable_config/', D .. '/', {
    D .. '/mpv.exe', D .. '/yt-dlp.exe', D .. '/curl.exe',
    D .. '/streamlink/bin/streamlink.exe', D .. '/streamlink.conf',
}, 'C:\\Users\\An')

io.write('== Portable: dung cong cu canh mpv.exe nhu truoc ==\n')
spawned = dispatch('mpvy', SITE)
check('mpvy: yt-dlp.exe canh mpv.exe', spawned[1] and spawned[1][1] == D .. '/yt-dlp.exe', joined(spawned))
check('mpvy: mpv.exe canh mpv.exe', spawned[2] and spawned[2][1] == D .. '/mpv.exe', joined(spawned))
spawned = dispatch('stream', SITE)
check('stream: streamlink.exe canh mpv.exe',
      spawned[1] and spawned[1][1] == D .. '/streamlink/bin/streamlink.exe', joined(spawned))
check('stream: --config=streamlink.conf canh mpv.exe',
      has(spawned[1], '--config=' .. D .. '/streamlink.conf'), joined(spawned))
spawned = dispatch('ytdl', SITE)
check('ytdl: yt-dlp.exe canh mpv.exe', spawned[1] and spawned[1][1] == D .. '/yt-dlp.exe', joined(spawned))
check('ytdl: van luu vao D:\\mpv nhu truoc', after(spawned[1], '-P') == D, joined(spawned))

io.write(string.format('\nprotocol_hook_windows_spec: %d pass, %d fail\n', pass, fail))
os.exit(fail == 0 and 0 or 1)
