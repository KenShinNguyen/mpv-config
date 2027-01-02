-- Kiem tra nhanh tai ve (mpv://ytdl, ytdla): yt-dlp chay bat dong bo, OSD bao
-- dang tai / xong / loi, va mpv chi mo ra de tai thi tu thoat khi xong.
--
-- Chay: python3 tools/check-tests.py   (hoac: luajit tests/protocol_hook_download_spec.lua)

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

local function dispatch(action, rawurl, params)
    stub.reset()
    info_log = {}
    local query = {}
    for k, v in pairs(params or {}) do query[#query + 1] = k .. '=' .. b64url(v) end
    stub.props['stream-open-filename'] = 'mpv://' .. action .. '/' .. b64url(rawurl)
        .. (#query > 0 and '/?' .. table.concat(query, '&') or '')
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


local function last_osd() return stub.osd[#stub.osd] or '' end
local function fire_timeouts() for _, t in ipairs(stub.timeouts) do t.fn() end end

local SITE = 'https://example.com/video/123'
local D = 'D:\\mpv'

-- Ban portable, co ffmpeg.exe canh mpv.exe.
install(D .. '/portable_config/', D .. '/',
        { D .. '/mpv.exe', D .. '/yt-dlp.exe', D .. '/ffmpeg.exe' }, 'C:\\Users\\An')

io.write('== Tai 1 link, mpv chi mo de tai: bao OSD, tai xong thi thoat ==\n')
stub.props['playlist-count'] = 1
stub.props['idle'], stub.props['force-window'] = nil, nil
stub.async_success = true
stub.async_result = {status = 0, stdout = 'D:\\mpv\\Video [abc].mp4\n', stderr = ''}
stub.async_auto = false
local spawned = dispatch('ytdl', SITE)
check('chay yt-dlp.exe canh mpv.exe', spawned[1] and spawned[1][1] == D .. '/yt-dlp.exe', joined(spawned))
check('khong con dung run (chay mu)', #stub.pending == 1, #stub.pending)
check('URL nguyen ven sau --', after(spawned[1], '--') == SITE, joined(spawned))
check('in duong dan file sau khi tai', after(spawned[1], '--print') == 'after_move:filepath', joined(spawned))
check('chi ro ffmpeg.exe', after(spawned[1], '--ffmpeg-location') == D .. '/ffmpeg.exe', joined(spawned))
check('OSD bao dang tai', last_osd():find('Dang tai', 1, true) ~= nil, last_osd())
check('giu cua so de hien OSD', stub.props['idle'] == 'yes' and stub.props['force-window'] == 'yes')
check('chua thoat khi dang tai', not stub.quit and #stub.timeouts == 0)
stub.pending[1]()
check('OSD bao tai xong', last_osd() == 'Tai xong 1 file', last_osd())
check('hen gio thoat', #stub.timeouts == 1 and stub.timeouts[1].sec == 3)
fire_timeouts()
check('thoat sau khi tai xong', stub.quit)

io.write('== Tai 2 link trong mot batch: chi thoat khi ca hai xong ==\n')
spawned = dispatch('ytdl', SITE .. ' https://example.com/video/456')
check('2 lan yt-dlp', #spawned == 2 and #stub.pending == 2, joined(spawned))
stub.pending[1]()
check('xong link 1: bao ten file, chua thoat',
      last_osd() == 'Xong: Video [abc].mp4' and #stub.timeouts == 0, last_osd())
stub.pending[2]()
check('xong ca hai', last_osd() == 'Tai xong 2 file' and #stub.timeouts == 1, last_osd())

io.write('== yt-dlp loi: bao dong loi cuoi, log khong lo URL, doi lau hon roi thoat ==\n')
stub.async_success = true
stub.async_result = {status = 1, stdout = '',
    stderr = 'WARNING: x\nERROR: [generic] Unsupported URL: https://secret.example/?sig=SECRET\n'}
local errs_before = #stub.rejected
spawned = dispatch('ytdl', SITE)
stub.pending[1]()
local osd_err = stub.osd[#stub.osd - 1] or ''
check('OSD hien dong loi cuoi', osd_err:find('Unsupported URL', 1, true) ~= nil, osd_err)
check('tong ket co loi', last_osd() == 'Tai xong 0, loi 1', last_osd())
local leaked = false
for _, e in ipairs(stub.rejected) do if e:find('SECRET', 1, true) then leaked = true end end
check('log loi khong chua URL ky so', not leaked and #stub.rejected > errs_before, joined(stub.rejected))
check('doi 8s roi thoat', #stub.timeouts == 1 and stub.timeouts[1].sec == 8)

io.write('== mpv dang co playlist khac: khong tu thoat, khong doi idle ==\n')
install(D .. '/portable_config/', D .. '/', { D .. '/mpv.exe', D .. '/yt-dlp.exe' }, 'C:\\Users\\An')
stub.async_result = {status = 0, stdout = 'D:\\mpv\\a.mp4\n', stderr = ''}
stub.props['playlist-count'] = 3
stub.props['idle'], stub.props['force-window'] = nil, nil
spawned = dispatch('ytdl', SITE)
check('khong co ffmpeg.exe thi khong them --ffmpeg-location',
      after(spawned[1], '--ffmpeg-location') == nil, joined(spawned))
stub.pending[1]()
check('khong hen gio thoat', #stub.timeouts == 0 and not stub.quit)
check('khong doi idle', stub.props['idle'] == nil)

io.write('== ytdla (am thanh) van co -f ba ==\n')
stub.props['playlist-count'] = 1
spawned = dispatch('ytdla', SITE)
check('-f ba --extract-audio', after(spawned[1], '-f') == 'ba' and has(spawned[1], '--extract-audio'), joined(spawned))
stub.pending[1]()

io.write('== Referer va ten file tu trang web ==\n')
local function output(title) return after(dispatch('ytdl', SITE, {title = title})[1], '-o') end
spawned = dispatch('ytdl', SITE, {referer = 'https://example.com/xem?a=1&b=2', title = 'Tập 1: 100% $HOME'})
check('chuyen Referer cho yt-dlp',
      after(spawned[1], '--add-headers') == 'Referer:https://example.com/xem?a=1&b=2', joined(spawned))
check('ten trang la dau ten file', after(spawned[1], '-o') == 'Tập 1_ 100_ _HOME [%(id)s].%(ext)s', joined(spawned))
check('URL van o cuoi, sau --', spawned[1][#spawned[1]] == SITE and spawned[1][#spawned[1] - 1] == '--', joined(spawned))
spawned = dispatch('ytdl', SITE)
check('khong co thi khong them option',
      not has(spawned[1], '--add-headers') and not has(spawned[1], '-o'), joined(spawned))
check('khong ra khoi thu muc tai', output('../../etc/x') == '_.._etc_x [%(id)s].%(ext)s', output('../../etc/x'))
check('khong mo rong thu muc nha', output('~/x') == '__x [%(id)s].%(ext)s', output('~/x'))
check('khong chen truong cua mau', output('%(url)s') == '_(url)s [%(id)s].%(ext)s', output('%(url)s'))
check('ten rong thi bo qua', output(' .. ') == nil, output(' .. '))
check('cat ten dai, khong vo ky tu UTF-8', output('a' .. ('ậ'):rep(60)) == 'a' .. ('ậ'):rep(39) .. ' [%(id)s].%(ext)s')

-- Compatibility with the FirefoxTweaksVN configuration.
for _, setting in ipairs({'yes', 'no'}) do
    mp.options.read_options = function(o) o.quit_after_ytdl = setting end
    install(D .. '/portable_config/', D .. '/', {D .. '/mpv.exe', D .. '/yt-dlp.exe'})
    stub.props['playlist-count'] = 1
    stub.props['idle'], stub.props['force-window'] = nil, nil
    spawned = dispatch('ytdla', SITE .. ' ' .. SITE .. '?a=1&b=2')
    check(setting .. ': detached batch', #spawned == 2 and #stub.pending == 0 and
          after(spawned[2], '--') == SITE .. '?a=1&b=2' and has(spawned[1], '--extract-audio'))
    check(setting .. ': no progress window', not stub.props['force-window'] and not stub.props['idle'])
    check(setting .. ': standalone quit', stub.quit == (setting == 'yes'))
    stub.props['playlist-count'] = 3
    dispatch('ytdl', SITE)
    check(setting .. ': preserve active playlist', not stub.quit)
end

io.write(string.format('\nprotocol_hook_download_spec: %d pass, %d fail\n', pass, fail))
os.exit(fail == 0 and 0 or 1)
