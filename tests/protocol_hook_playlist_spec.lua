-- Playlist tai tu mang (mpvp/list) duoc luu vao file tam nen mpv coi la playlist
-- tren may. Khong muc nao trong do duoc tro toi file tren may hay may SMB la.

local here = arg[0]:match('^(.*[/\\])') or './'
package.path = here .. '?.lua;' .. package.path
local stub = require('mpv_stub')
local real_getenv = os.getenv
local dir = real_getenv('TEMP') or real_getenv('TMPDIR') or '/tmp'
local file = dir:gsub('[/\\]+$', '') .. '/mpv-protocol-hook.m3u8'
dofile(here .. '../scripts/protocol_hook.lua')

local pass, fail = 0, 0
local function check(name, ok)
    if ok then pass = pass + 1 else fail = fail + 1 end
    print((ok and '  ok    ' or '  FAIL  ') .. name)
end

local B = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_'
local function b64(s)
    local bits = s:gsub('.', function(c)
        local r, n = '', c:byte()
        for i = 7, 0, -1 do r = r .. (math.floor(n / 2 ^ i) % 2) end
        return r
    end)
    bits = bits .. ('0'):rep((6 - #bits % 6) % 6)
    return (bits:gsub('%d%d%d%d%d%d', function(x)
        local n = tonumber(x, 2)
        return B:sub(n + 1, n + 1)
    end))
end

-- Tra ve noi dung playlist tam, nil neu bi tu choi.
local function open(body, url, query)
    os.remove(file)
    stub.reset()
    stub.subprocess_stdout = body
    stub.props['stream-open-filename'] = 'mpv://mpvp/' .. b64(url or 'https://tv.example/a/list.m3u8?k=1') .. '/' .. (query or '')
    stub.hook()
    local f = io.open(file, 'rb')
    if not f then return nil end
    local text = f:read('*a')
    f:close()
    os.remove(file)
    return text
end

local GOOD = 'https://cdn.example/1.ts'
-- May chu khong tra loi khong duoc giu mpv dung im; playlist tai do thi bo.
open('#EXTM3U\n' .. GOOD .. '\n')
check('curl co gioi han thoi gian', table.concat(stub.spawned[1], ' '):find('--max-time 30', 1, true))
stub.subprocess_status = 28
check('qua thoi gian thi tu choi', open('#EXTM3U\n' .. GOOD .. '\n') == nil and #stub.rejected > 0)
stub.subprocess_status = 0
local bad = {
    'file:///C:/secret.mkv', 'FILE:///etc/passwd', '\\\\evil\\share\\a.mkv',
    'edl:///etc/passwd', 'memory://x', 'smb://evil/share/a', 'lavf://file:/etc/passwd',
    'https://ok.example/\\\\evil\\share',
}
for _, entry in ipairs(bad) do
    for _, query in ipairs({'', '?hls=1'}) do
        check('tu choi ' .. entry .. query, open('#EXTM3U\n' .. entry .. '\n', nil, query) == nil
            and #stub.rejected > 0)
        check('bo rieng dong ' .. entry .. query,
            open('#EXTM3U\n' .. entry .. '\n' .. GOOD .. '\n', nil, query) == '#EXTM3U\n' .. GOOD .. '\n')
    end
end

-- The HLS cung co URI ma ffmpeg se mo.
for _, tag in ipairs({
    '#EXT-X-KEY:METHOD=AES-128,URI="\\\\evil\\share\\k"',
    '#EXT-X-KEY:METHOD=AES-128,URI="file:///etc/passwd"',
    '#EXT-X-KEY:METHOD=AES-128,URI=\\\\evil\\share\\k',
    '#EXT-X-MAP:URI=https://a/,URI="file:///etc/passwd"',
    '#EXT-X-MAP:URI="https://a/",URI="file:///etc/passwd"',
    '#EXT-X-MEDIA:TYPE=AUDIO,URI="file:///etc/passwd',
}) do
    check('bo the ' .. tag, open('#EXTM3U\n' .. tag .. '\n' .. GOOD) == '#EXTM3U\n' .. GOOD .. '\n')
end

-- Dau file quyet dinh mpv hieu theo dinh dang nao.
for _, head in ipairs({'# mpv EDL v0', 'ffconcat version 1.0', '[playlist]'}) do
    local text = open(head .. '\n' .. GOOD .. '\n') or ''
    check('dong dau van la #EXTM3U: ' .. head, text:sub(1, 8) == '#EXTM3U\n')
end
check('khong con dong nao la duong dan tren may', open('[playlist]\nFile1=file:///etc/passwd\n')
    == '#EXTM3U\nhttps://tv.example/a/[playlist]\nhttps://tv.example/a/File1=file:///etc/passwd\n')

-- Playlist binh thuong: link tuong doi duoc ghep theo dia chi playlist.
check('ghep link tuong doi', open('\239\187\191#EXTM3U\r\n#EXTINF:-1 tvg-logo="x",VTV 1\r\n/live/1.ts\r\nseg 2.ts\r\n//cdn.example/3.ts\r\nrtmp://tv.example/4\r\n')
    == '#EXTM3U\n#EXTINF:-1 tvg-logo="x",VTV 1\nhttps://tv.example/live/1.ts\nhttps://tv.example/a/seg%202.ts\nhttps://cdn.example/3.ts\nrtmp://tv.example/4\n')
check('giu http va cong', open('/1.ts\n', 'http://tv.example:8080/x.m3u') == '#EXTM3U\nhttp://tv.example:8080/1.ts\n')
check('ghep URI cua khoa', open('#EXT-X-KEY:METHOD=AES-128,URI="k.bin",IV=0x1\n' .. GOOD)
    == '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="https://tv.example/a/k.bin",IV=0x1\n' .. GOOD .. '\n')
check('giu khoa data:', open('#EXT-X-KEY:METHOD=AES-128,URI="data:text/plain;base64,AA=="\n' .. GOOD)
    == '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="data:text/plain;base64,AA=="\n' .. GOOD .. '\n')

print(('\nprotocol_hook_playlist_spec: %d pass, %d fail'):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
