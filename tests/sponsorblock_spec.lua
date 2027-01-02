-- SponsorBlock chi duoc gui ma bam rut gon cua ID lay tu link YouTube, khong gui
-- ID hay ten tep tren may. Tai chay nen, co gioi han thoi gian.

local here = arg[0]:match('^(.*[/\\])') or './'
package.path = here .. '?.lua;' .. package.path
local stub = require('mpv_stub')
local mp, events, toggle, observed, aborted = stub.mp, {}, nil, nil, {}
function mp.register_event(name, fn) events[name] = fn end
function mp.add_key_binding(_, _, fn) toggle = fn end
function mp.observe_property(_, _, fn) observed = fn end
function mp.unobserve_property() observed = nil end
local start_async = mp.command_native_async
function mp.command_native_async(t, cb)
    start_async(t, cb)
    return #stub.spawned
end
function mp.abort_async_command(id) aborted[#aborted + 1] = id end
function mp.utils.parse_json(s) return s ~= '' and load_json(s) or nil end
-- JSON gia: test dat san bang Lua can tra ve.
function load_json(s) return stub.json[s] end
stub.json = {}
stub.async_auto = false
local settings = {}
mp.options.read_options = function(o) for k, v in pairs(settings) do o[k] = v end end
local function load(opts)
    settings = opts or {}
    dofile(here .. '../scripts/sponsorblock_minimal.lua')
end
load()

local pass, fail = 0, 0
local function ok(name, value, detail)
    if value then pass = pass + 1 else fail = fail + 1 end
    print((value and '  ok    ' or '  FAIL  ') .. name .. (value and '' or ' -> ' .. tostring(detail)))
end
local function open(props)
    events['end-file']()
    stub.reset()
    stub.props = props
    events['file-loaded']()
    return table.concat(stub.spawned[1] or {}, ' ')
end

local SERVER = 'https://sponsor.ajay.app/api/skipSegments'
local function check(name, prefix, props)
    local args = open(props)
    if not prefix then return ok(name, #stub.spawned == 0, args) end
    ok(name, args:sub(-#SERVER - 5) == SERVER .. '/' .. prefix
        and args:find('--max-time', 1, true) and not args:find(props.id, 1, true), args)
end

-- So voi hashlib.sha256 cua Python.
for id, prefix in pairs({
    ['dQw4w9-_gXc'] = '78c6', ['dQw4w9WgXcQ'] = '5f6b', ['aqz-KE-bpKQ'] = '671e',
    ['jNQXAC9IVRw'] = '6745', ['___________'] = 'e132', ['-----------'] = '095d',
}) do check('SHA-256 ' .. id, prefix, {path = 'https://youtu.be/' .. id, id = id}) end

local ID, HASH = 'dQw4w9-_gXc', '78c6'
for _, url in ipairs({
    'https://www.youtube.com/watch?v=' .. ID, 'https://m.youtube.com/watch?list=x&v=' .. ID .. '&t=1',
    'https://youtu.be/' .. ID .. '?si=x', 'https://www.youtube.com/shorts/' .. ID,
    'https://www.youtube.com/live/' .. ID, 'https://www.youtube-nocookie.com/embed/' .. ID,
    'https://www.youtube.com/v/' .. ID, 'https://yewtu.be/watch?v=' .. ID,
    'https://invidious.example.org/watch?v=' .. ID, 'ytdl://' .. ID,
    'ytdl://https://youtu.be/' .. ID, 'ytdl://youtu.be/' .. ID,
}) do check(url, HASH, {path = url, id = ID}) end

for _, path in ipairs({
    '/home/me/Phim rieng-HopDongMuaNha2026.mkv', 'D:\\Phim\\a-HopDongMuaNha2026.mkv',
    '/home/me/watch?v=' .. ID .. '.mkv', 'youtu.be/' .. ID .. '.mkv',
    'https://example.com/watch?v=' .. ID, 'https://youtube.com.evil.example/watch?v=' .. ID,
    'https://example.com/?u=https://youtu.be/' .. ID, 'https://www.youtube.com/playlist?list=PL12345678901',
    'ytdl://PL1234567890123456', 'ytdl://ytsearch:abc',
}) do check('khong gui: ' .. path, nil, {path = path}) end

check('tep da tai co PURL', HASH, {id = ID, path = '/home/me/a.mkv', ['metadata/by-key/PURL'] = 'https://www.youtube.com/watch?v=' .. ID})
check('referer YouTube', HASH, {id = ID, path = 'https://cdn.example/a', ['http-header-fields'] = 'Referer: https://www.youtube.com/watch?v=' .. ID})

-- Ket qua: chi lay video trung ID, khong lay video khac trung ma bam.
local video = {path = 'https://youtu.be/' .. ID}
stub.json.hit = {{videoID = 'khac_______', segments = {{segment = {0, 99}}}}, {videoID = ID, segments = {{segment = {10, 20}}}}}
stub.json.miss = {stub.json.hit[1]}
local function finish(body, status)
    stub.async_result = {status = status or 0, stdout = body}
    local fire = stub.pending[#stub.pending]
    fire()
end
open(video)
toggle()
ok('dang tai thi bao dang tai', stub.osd[1] == '[sponsorblock] loading', stub.osd[1])
finish('hit')
ok('bat dau theo doi', observed ~= nil)
observed('time-pos', 5)
ok('ngoai doan thi khong tua', stub.props['time-pos'] == nil)
observed('time-pos', 12)
ok('tua qua doan quang cao', stub.props['time-pos'] == 20.01, stub.props['time-pos'])
toggle()
ok('tat duoc', observed == nil)

open(video)
finish('miss')
ok('chi co video khac trung ma bam', observed == nil)
for _, case in ipairs({{'', 0}, {'hit', 28}}) do
    open(video)
    finish(unpack(case))
    ok('tai hong thi bo qua, status ' .. case[2], observed == nil)
end

open(video)
local late = stub.pending[1]
aborted = {}
events['end-file']()
ok('dong video thi huy luot tai', #aborted == 1)
stub.async_result = {status = 0, stdout = 'hit'}
late()
ok('ket qua den muon bi bo', observed == nil)

load({hash = ''})
ok('hash khac "true" thi gui ID', open(video):find('videoID=' .. ID, 1, true))
stub.json.plain = {{segment = {10, 20}}}
finish('plain')
ok('doc ket qua khong bam', observed ~= nil)

print(('\nsponsorblock_spec: %d pass, %d fail'):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
