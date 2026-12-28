-- Kiem tra sub-fallback.lua: phu de YouTube tai hong (vd. ban dich tu dong
-- sang tieng Viet bi HTTP 429) thi phai tu chuyen sang phu de ke tiep theo
-- thu tu slang, khong duoc chon lai track da hong va khong dung vao phu de
-- cua file khac.
--
-- Chay: python3 tools/check-tests.py   (hoac: luajit tests/sub_fallback_spec.lua)

local here = arg[0]:match('^(.*)[/\\][^/\\]*$') or '.'
package.path = here .. '/?.lua;' .. package.path
local stub = require('mpv_stub')
local mp = stub.mp

local now = 50
function mp.get_time() return now end
local pass, fail = 0, 0
local function check(name, ok, detail)
    if ok then pass = pass + 1 else
        fail = fail + 1
        io.write(string.format('  SAI: %s\n       %s\n', name, tostring(detail)))
    end
end

local events, osd, enabled_level = {}, {}, nil
function mp.register_event(name, fn) events[name] = fn end
function mp.enable_messages(level) enabled_level = level end
function mp.osd_message(s) osd[#osd + 1] = s end

local TT = 'https://www.youtube.com/api/timedtext?v=x&kind=asr&lang=en'
local function tracks()
    return {
        {id = 1, type = 'video'},
        {id = 1, type = 'audio'},
        {id = 1, type = 'sub', lang = 'en', external = true, ['external-filename'] = TT .. '&fmt=srt'},
        {id = 2, type = 'sub', lang = 'en-orig', external = true, ['external-filename'] = TT .. '&orig=1&fmt=srt'},
        {id = 3, type = 'sub', lang = 'vi', external = true, ['external-filename'] = TT .. '&tlang=vi&fmt=srt'},
    }
end

local function fail_log(url)
    -- mpv gui text kem ky tu xuong dong o cuoi
    events['log-message']({prefix = 'stream', level = 'error', text = 'Failed to open ' .. url .. '.\n'})
end

local function new_file(sid)
    stub.props['track-list'] = tracks()
    stub.props['sid'] = sid
    stub.props['options/slang'] = {'vi', 'vie', 'en', 'eng'}
    osd = {}
    events['file-loaded']()
end

dofile(here .. '/../scripts/sub-fallback.lua')
check('dang ky log-message', events['log-message'] ~= nil, 'khong co handler')
check('dang ky file-loaded', events['file-loaded'] ~= nil, 'khong co handler')
check('bat log muc warn tro len', enabled_level == 'warn' or enabled_level == 'error'
      or enabled_level == 'v' or enabled_level == 'info', tostring(enabled_level))

-- 1. vi (sid 3) hong -> chuyen sang en (sid 1), track dau tien khop 'en'
new_file(3)
fail_log(TT .. '&tlang=vi&fmt=srt')
check('vi hong -> chuyen sang en', stub.props['sid'] == 1, tostring(stub.props['sid']))
check('co bao OSD', #osd == 1, table.concat(osd, ' | '))

-- 2. en cung hong -> sang en-orig (lang 'en-orig' khop 'en'), khong quay lai vi
fail_log(TT .. '&fmt=srt')
check('en hong -> sang en-orig', stub.props['sid'] == 2, tostring(stub.props['sid']))

-- 3. het track -> tat phu de, khong lap
fail_log(TT .. '&orig=1&fmt=srt')
check('het track -> sid=no', stub.props['sid'] == 'no', tostring(stub.props['sid']))

-- 4. File moi: danh sach track hong duoc xoa
new_file(3)
fail_log(TT .. '&tlang=vi&fmt=srt')
check('file moi: vi hong lai chuyen sang en', stub.props['sid'] == 1, tostring(stub.props['sid']))

-- 5. Loi khong phai phu de YouTube (vd. video) -> khong dong vao sid
new_file(3)
fail_log('https://rr1.googlevideo.com/videoplayback?itag=248')
check('loi video khong doi sid', stub.props['sid'] == 3, tostring(stub.props['sid']))

-- 6. Dang tat phu de (sid=no) -> khong tu bat
new_file('no')
fail_log(TT .. '&tlang=vi&fmt=srt')
check('sid=no giu nguyen', stub.props['sid'] == 'no', tostring(stub.props['sid']))

-- 7. Log khong phai "Failed to open" -> bo qua
new_file(3)
events['log-message']({prefix = 'cplayer', level = 'warn', text = 'something about timedtext'})
check('log khac bo qua', stub.props['sid'] == 3, tostring(stub.props['sid']))

local function limit()
    events['log-message']({prefix='ffmpeg',text='https: HTTP error 429 Too Many Requests'})
end
local key = 'user-data/mpv/sub-429-until'
new_file(3)
limit()
fail_log('https://rr1.googlevideo.com/videoplayback?itag=248')
fail_log(TT .. '&tlang=vi&fmt=srt')
check('429 media khong chan phu de', not stub.props[key])
-- mpv 0.42+: cung loi nay nhung do backend libcurl ghi.
new_file(3)
events['log-message']({prefix='curl',text='HTTP error 429\n'})
fail_log(TT .. '&tlang=vi&fmt=srt')
check('429 tu libcurl cung bat cooldown',stub.props[key]==170)
stub.props[key]=nil
new_file(3)
events['log-message']({prefix='curl',text='HTTP error 404\n'})
fail_log(TT .. '&tlang=vi&fmt=srt')
check('loi libcurl khac khong bat cooldown',not stub.props[key])
new_file(3)
table.insert(stub.props['track-list'], {id=4,type='sub',lang='vi',['external-filename']=TT..'&tlang=vi&fmt=vtt'})
limit()
fail_log(TT .. '&tlang=vi&fmt=srt')
check('429 bo qua ban dich trung',stub.props.sid==1 and stub.props[key]==170)
fail_log(TT .. '&fmt=srt')
check('khong tiep tuc goi khi ban goc cung hong',stub.props.sid=='no')
local opt = 'file-local-options/ytdl-raw-options'
stub.props['ytdl-raw-options']={['sub-lang']='vi.*,en.*',['cookies-from-browser']='brave'}
stub.props.path = '/tmp/video.mkv'
stub.hook()
check('khong doi file local',not stub.props[opt])
stub.props.path='https://www.youtube.com/watch?v=x'
stub.hook()
check('cooldown khi reload',stub.props[opt]['sub-lang']=='vi-orig,en-orig,en' and stub.props[opt]['cookies-from-browser']=='brave')
stub.props[opt]=nil
now=171
stub.hook()
check('het cooldown', not stub.props[opt])

new_file(3)
stub.props['secondary-sid'] = 1
fail_log(TT .. '&fmt=srt')
check('failed secondary leaves primary alone', stub.props.sid == 3 and stub.props['secondary-sid'] == 'no')
new_file(3)
stub.props['secondary-sid'] = 1
fail_log(TT .. '&tlang=vi&fmt=srt')
check('promote English once', stub.props.sid == 1 and stub.props['secondary-sid'] == 'no')

io.write(string.format('sub_fallback_spec: %d pass, %d fail\n', pass, fail))
os.exit(fail == 0 and 0 or 1)
