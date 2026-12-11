-- Kiem tra protocol_hook tren macOS khong chan nham URL thuong.
--
-- Tren macOS, khi trinh duyet mo link mpv://ACTION/BASE64, mpv bo tien to
-- "mpv://" va chi dua "ACTION/BASE64" vao stream-open-filename, nen script
-- phai gan lai tien to. Truoc day no gan cho MOI duong dan, ke ca link https
-- go tu terminal (`mpv "https://..."`): "www.youtube.com" bi giai base64 ra
-- rac, roi bi bao "tu choi: URL da giai ma chua ky tu khong hop le".
--
-- Chay: python3 tools/check-tests.py   (hoac: luajit tests/protocol_hook_macos_spec.lua)

local here = arg[0]:match('^(.*)[/\\][^/\\]*$') or '.'
package.path = here .. '/?.lua;' .. package.path
local stub = require('mpv_stub')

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

-- getOS() doan he dieu hanh tu package.cpath: duoi .dylib => MacOS.
package.cpath = '/opt/homebrew/lib/lua/5.1/?.dylib'
_G.print = function() end
dofile(here .. '/../scripts/protocol_hook.lua')
assert(stub.hook, 'protocol_hook chua dang ky on_load hook')

local function open(filename)
    stub.reset()
    stub.props['stream-open-filename'] = filename
    stub.hook()
end

local function joined(t)
    local out = {}
    for _, v in ipairs(t) do
        out[#out + 1] = type(v) == 'table' and table.concat(v, ' ') or tostring(v)
    end
    return table.concat(out, ' | ')
end

io.write('== URL thuong mo tu terminal: khong duoc bi tu choi ==\n')
for _, u in ipairs({
    'https://www.youtube.com/watch?v=7iEjie-uyUc',
    'http://example.com/video.mp4',
    '/Users/mac/Movies/phim.mkv',
    'phim.mkv',
    './phim.mkv',
    'Movies/phim.mkv',
}) do
    open(u)
    check(u, #stub.rejected == 0 and #stub.spawned == 0,
          'rejected: ' .. joined(stub.rejected) .. ' spawned: ' .. joined(stub.spawned))
end

io.write('== Link mpv:// da bi macOS bo tien to: van phai xu ly ==\n')
local REAL = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ'
open('ytdl/' .. b64url(REAL))
local found = false
for _, argv in ipairs(stub.spawned) do
    for _, a in ipairs(argv) do if a == REAL then found = true end end
end
check('ytdl/BASE64 -> chay yt-dlp voi URL that', found and #stub.rejected == 0,
      'rejected: ' .. joined(stub.rejected) .. ' spawned: ' .. joined(stub.spawned))

io.write('== YouTube mpvy: keep the original URL for the native mpv hook ==\n')
for _, watch in ipairs({REAL, 'https://youtu.be/dQw4w9WgXcQ'}) do
    open('mpv://mpvy/' .. b64url(watch))
    -- Phat ngay trong tien trinh nay: khong spawn, stream-open-filename = URL
    -- goc de ytdl_hook cua mpv xu ly.
    check('mpvy plays in this mpv: ' .. watch,
          #stub.spawned == 0 and stub.props['stream-open-filename'] == watch
              and #stub.rejected == 0,
          'spawned: ' .. joined(stub.spawned) .. ' sof: ' .. tostring(stub.props['stream-open-filename']))
end

-- An existing relative path wins even when it also looks like ACTION/BASE64.
local collision = 'ytdl/' .. b64url(REAL)
local original_info = require('mp.utils').file_info
require('mp.utils').file_info = function(path)
    if path == collision then return {is_file=true} end
    return original_info(path)
end
open(collision)
check('relative media has priority over a stripped protocol URL',
      #stub.spawned == 0 and #stub.rejected == 0, joined(stub.spawned))
require('mp.utils').file_info = original_info

io.write('== Batch tu Handlers Helper (macOS) sau khi bi bo tien to ==\n')
do
    local A, B = 'https://www.youtube.com/watch?v=aaaaaaaaaaa', 'https://www.twitch.tv/somechannel'
    open('stream/' .. b64url(A .. ' ' .. B) .. '/?referer=' .. b64url('https://www.youtube.com/'))
    local seen = {}
    for _, argv in ipairs(stub.spawned) do
        for _, a in ipairs(argv) do seen[a] = true end
    end
    check('stream/BASE64(batch)/?referer -> moi link mot streamlink',
          #stub.rejected == 0 and #stub.spawned == 2 and seen[A] and seen[B],
          'rejected: ' .. joined(stub.rejected) .. ' spawned: ' .. joined(stub.spawned))
end

io.write(string.format('\nprotocol_hook_macos_spec: %d pass, %d fail\n', pass, fail))
os.exit(fail == 0 and 0 or 1)
