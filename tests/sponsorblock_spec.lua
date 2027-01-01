-- SponsorBlock chi duoc gui ID lay tu link YouTube, khong gui ten tep tren may.

local here = arg[0]:match('^(.*[/\\])') or './'
package.path = here .. '?.lua;' .. package.path
local stub = require('mpv_stub')
local events = {}
function stub.mp.register_event(name, fn) events[name] = fn end
dofile(here .. '../scripts/sponsorblock_minimal.lua')

local pass, fail = 0, 0
local function check(name, expected, props)
    stub.reset()
    stub.props = props
    events['file-loaded']()
    local sent
    for _, arg in ipairs(stub.spawned[1] or {}) do sent = sent or arg:match('^videoID=(.*)') end
    local ok = sent == expected and (expected ~= nil or #stub.spawned == 0)
    if ok then pass = pass + 1 else fail = fail + 1 end
    print((ok and '  ok    ' or '  FAIL  ') .. name .. (ok and '' or ' -> ' .. tostring(sent)))
end

local ID = 'dQw4w9-_gXc'
for _, url in ipairs({
    'https://www.youtube.com/watch?v=' .. ID, 'https://m.youtube.com/watch?list=x&v=' .. ID .. '&t=1',
    'https://youtu.be/' .. ID .. '?si=x', 'https://www.youtube.com/shorts/' .. ID,
    'https://www.youtube.com/live/' .. ID, 'https://www.youtube-nocookie.com/embed/' .. ID,
    'https://www.youtube.com/v/' .. ID, 'https://yewtu.be/watch?v=' .. ID,
    'https://invidious.example.org/watch?v=' .. ID, 'ytdl://' .. ID,
    'ytdl://https://youtu.be/' .. ID, 'ytdl://youtu.be/' .. ID,
}) do check(url, ID, {path = url}) end

for _, path in ipairs({
    '/home/me/Phim rieng-HopDongMuaNha2026.mkv', 'D:\\Phim\\a-HopDongMuaNha2026.mkv',
    '/home/me/watch?v=' .. ID .. '.mkv', 'youtu.be/' .. ID .. '.mkv',
    'https://example.com/watch?v=' .. ID, 'https://youtube.com.evil.example/watch?v=' .. ID,
    'https://example.com/?u=https://youtu.be/' .. ID, 'https://www.youtube.com/playlist?list=PL12345678901',
    'ytdl://PL1234567890123456', 'ytdl://ytsearch:abc',
}) do check('khong gui: ' .. path, nil, {path = path}) end

check('tep da tai co PURL', ID, {path = '/home/me/a.mkv', ['metadata/by-key/PURL'] = 'https://www.youtube.com/watch?v=' .. ID})
check('referer YouTube', ID, {path = 'https://cdn.example/a', ['http-header-fields'] = 'Referer: https://www.youtube.com/watch?v=' .. ID})

print(('\nsponsorblock_spec: %d pass, %d fail'):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
