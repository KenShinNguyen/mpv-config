-- protocol_hook.lua
-- handlers.json: https://searchfox.org/mozilla-central/source/uriloader/exthandler/tests/unit/handlers.json
-- named pipe: mpv.exe --input-ipc-server=\\.\pipe\mpvsocket
--
-- Canonical source: https://github.com/KenShinNguyen/mpv-config (scripts/protocol_hook.lua)
-- FirefoxTweaksVN distributes a snapshot of this file.
--   1. safe_url(): loc URL va tham so ngay tai on_load hook, truoc khi dispatch.
--   2. Moi lenh ngoai chay bang argv (run()) thay vi noi chuoi cho mp.command().
--   3. ipc() ghi thang JSON vao named pipe, khong qua cmd.exe.
--   4. piper() bo pipeline shell, dung yt-dlp -g roi spawn mpv bang argv.
--   5. EA() chi chay app nam trong allowed_apps (mac dinh rong = tat).
--   6. Khong ghi URL, argv hay stderr cua chuong trinh ngoai vao log.
--   7. Batch nhieu link (Handlers Helper) duoc kiem tra tung link, khong
--      bi tu choi vi dau cach giua cac link; mpvy nhan ca batch.
--   8. safe_link(): link va phu de tu trinh duyet phai co scheme mang trong
--      LINK_SCHEMES; khong mo file tren may hay duong dan UNC (//may/share).
--   9. safe_playlist(): playlist tai ve file tam cung chi duoc tro ra mang.
--  10. file_title(): ten file do trang web dat khong ra khoi thu muc tai duoc.
--  11. iptv(): curl co gioi han thoi gian, va bo playlist tai do.
--
-- SHELL INJECTION -- vi sao phai doi:
-- Script nay la handler cho scheme mpv://, tuc URL den THANG TU TRINH DUYET.
-- Ban cu dung mp.command('run cmd /c ... ' .. url .. ' ...'). Tren Windows
-- `cmd /c` phan tich lai chuoi do, nen mot dau '&' -- co mat trong gan nhu moi
-- URL YouTube -- da du de cat lenh lam doi va chay lenh thu hai. Ham escape duy
-- nhat cua ban cu, escapeqs(), chi doi '&' thanh '^&' va chi duoc goi trong
-- piper(). Tren Linux khong co shell nen '&' vo hai, nhung URL bat dau bang '-'
-- lai bi streamlink/yt-dlp hieu la option (--player=..., --exec=...) va cung
-- chay duoc lenh tuy y.

local utils = require 'mp.utils'
local msg = require 'mp.msg'
local opts = require "mp.options"

local options = {
    cwd = '',
    ipcMode = false,
    proxy = '',
    nogeometry = true,
    stream_quality = '720p,best,worst',
    -- FirefoxTweaksVN uses yes/no for detached downloads. The default
    -- here keeps the progress window until all downloads have finished.
    quit_after_ytdl = 'managed',
    -- Danh sach app duoc phep chay qua `mpv://...?app=<base64>`, ngan cach bang
    -- dau phay. De RONG (mac dinh) = tat han tinh nang do: tham so `app` do
    -- trang web quyet dinh, nen neu khong gioi han thi bat ky trang nao cung
    -- chay duoc chuong trinh bat ky tren may.
    allowed_apps = '',
    -- Trinh duyet de yt-dlp lay cookie khi mo link YouTube qua mpv://.
    -- auto = brave tren macOS (giong profile youtube-auto-brave trong
    -- profiles.conf), khong dung o he dieu hanh khac. no = tat.
    youtube_cookies = 'auto',
}

opts.read_options(options, "protocol_hook")


-- MPV folder
local cwd = options.cwd
--Beta feature, Windows only (for now), true = on, false = off. check -- named pipe
local ipcMode = options.ipcMode
local default_proxy = options.proxy ~= '' and options.proxy or false
local nogeometry = options.nogeometry
local stream_quality = options.stream_quality
local detached_download = options.quit_after_ytdl == 'yes' or options.quit_after_ytdl == 'no'

local allowed_apps = {}
for app in options.allowed_apps:gmatch('[^,]+') do
    allowed_apps[app:match('^%s*(.-)%s*$')] = true
end


local function getOS()
    local platform = mp.get_property('platform')
    if platform == 'darwin' then return 'MacOS' end
    if platform == 'windows' then return 'Windows' end
    if platform == 'linux' then return 'Linux' end
    local BinaryFormat = package.cpath
    --print(BinaryFormat)
    if BinaryFormat:match("dll$") then
        return "Windows"
    elseif BinaryFormat:match("so$") then
        if BinaryFormat:match("homebrew") then
            return "MacOS"
        else
            return "Linux"
        end
    elseif BinaryFormat:match("dylib$") then
        return "MacOS"
    end
end

local osv = getOS()

-- THU MUC: ban cu doan thu muc chua mpv.exe bang cach cat '/portable_config'
-- khoi thu muc cau hinh. Chi dung voi ban portable; ban Windows cai thuong de
-- cau hinh o %APPDATA%\mpv, noi khong co mpv.exe, yt-dlp.exe hay streamlink.
local function expand(path)
    local r = mp.command_native({'expand-path', path})
    if type(r) ~= 'string' or r == '' or r:find('^~~') then return nil end
    return (r:gsub('[/\\]+$', ''))
end

local config_dir = expand('~~home/') or ''
local portable = config_dir:find('[/\\]portable_config$') ~= nil
local user_cwd = cwd ~= ''
if not user_cwd then
    if osv == 'Windows' then
        -- ~~exe_dir/: thu muc chua mpv.exe (chi co tren Windows).
        cwd = expand('~~exe_dir/') or config_dir:gsub('[/\\]portable_config$', '')
    else
        cwd = config_dir
    end
end

local function is_file(path)
    local info = utils.file_info(path)
    return info ~= nil and info.is_file == true
end

-- Chuong trinh ngoai. Windows: <cwd>/<rel> neu co (ban portable de san
-- yt-dlp.exe, curl.exe, streamlink canh mpv.exe); khong co thi dung ten tran
-- de Windows tim trong PATH. He dieu hanh khac: luon tim trong PATH.
local function tool(rel, name)
    if osv == 'Windows' and is_file(cwd..'/'..rel) then
        return cwd..'/'..rel
    end
    return name
end

-- streamlink.conf: canh mpv.exe (ban portable cu) hoac trong thu muc cau hinh.
local function streamlink_conf()
    for _, dir in ipairs({cwd, config_dir}) do
        if dir ~= '' and is_file(dir..'/streamlink.conf') then
            return dir..'/streamlink.conf'
        end
    end
    return nil
end

-- Noi yt-dlp luu file (nhanh ytdl): cwd= neu nguoi dung dat, thu muc ban
-- portable nhu truoc; ban cai thuong thi Downloads (thu muc mpv.exe co the la
-- Program Files, khong ghi duoc).
local function download_dir()
    if user_cwd or portable then return cwd end
    local home = os.getenv('USERPROFILE')
    if home and home ~= '' then return home..'/Downloads' end
    return nil
end

-- File tam (playlist IPTV): thu muc tam cua he dieu hanh, de khong ghi vao
-- Program Files hay vao repo cau hinh.
local function temp_file(name)
    local dir = os.getenv('TEMP') or os.getenv('TMPDIR') or '/tmp'
    return (dir:gsub('[/\\]+$', ''))..'/'..name
end

--[[function getOS(cmd, raw)
  local f = assert(io.popen(cmd, 'r'))
  local s = assert(f:read('*a'))
  f:close()
  if raw then return s end
  s = string.gsub(s, '^%s+', '')
  s = string.gsub(s, '%s+$', '')
  s = string.gsub(s, '[\n\r]+', ' ')
  return s
end

function getOS()
	-- ask LuaJIT first
	if jit then
		return jit.os
	end

	-- Unix, Linux variants
	local fh,err = assert(io.popen("uname -o 2>/dev/null","r"))
	if fh then
		osname = fh:read()
	end

	return osname or "Windows"
end

print(getOS())]]--



--print(getOS())

local function parseqs(url)
    -- return 0-based index to use with --playlist-start

    local query = url:match("%?.+")
    if not query then return nil end

    local args = {}
    for arg, param in query:gmatch("(%a+)=([^&?]+)") do
        if arg and param then
            args[arg] = param
        end
    end
    return args
end

local function split(text, delim)
    -- returns an array of fields based on text and delimiter (one character only)
    local result = {}
    local magic = "().%+-*?[]^$"

    if delim == nil then
        delim = "%s"
    elseif string.find(delim, magic, 1, true) then
        -- escape magic
        delim = "%"..delim
    end

    local pattern = "[^"..delim.."]+"
    for w in string.gmatch(text, pattern) do
        table.insert(result, w)
    end
    return result
end

local b='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/' -- You will need this for encoding/decoding
-- encoding
local function enc(data)
    return ((data:gsub('.', function(x)
        local r,b='',x:byte()
        for i=8,1,-1 do r=r..(b%2^i-b%2^(i-1)>0 and '1' or '0') end
        return r;
    end)..'0000'):gsub('%d%d%d?%d?%d?%d?', function(x)
        if (#x < 6) then return '' end
        local c=0
        for i=1,6 do c=c+(x:sub(i,i)=='1' and 2^(6-i) or 0) end
        return b:sub(c+1,c+1)
    end)..({ '', '==', '=' })[#data%3+1])
end

-- decoding
local function dec(data)
    data = string.gsub(data, '[^'..b..'=]', '')
    return (data:gsub('.', function(x)
        if (x == '=') then return '' end
        local r,f='',(b:find(x)-1)
        for i=6,1,-1 do r=r..(f%2^i-f%2^(i-1)>0 and '1' or '0') end
        return r;
    end):gsub('%d%d%d?%d?%d?%d?%d?%d?', function(x)
        if (#x ~= 8) then return '' end
        local c=0
        for i=1,8 do c=c+(x:sub(i,i)=='1' and 2^(8-i) or 0) end
            return string.char(c)
    end))
end

local function atobUrl(url)
    url = string.gsub(url, '_', '/')
    url = string.gsub(url, '-', '+')
    url = dec(url)
    return url
end

local function regexEscape(str)
    return str:gsub("[%(%)%.%%%+%-%*%?%[%^%$%]]", "%%%1")
end
-- you can use return and set your own name if you do require() or dofile()

-- like this: str_replace = require("string-replace")
-- return function (str, this, that) -- modify the line below for the above to work
local function replace (str, this, that)
    return str:gsub(regexEscape(this), that:gsub("%%", "%%%%")) -- only % needs to be escaped for 'that'
end

local function exec(args)

    return mp.command_native({
        name = "subprocess",
        args = args,
        capture_stdout = true,
        capture_stderr = true,
    })
end

local function stripqs(s)
    return string.gsub(s, '&.*', '')
end

-- (Da xoa escapeqs(): no chi doi '&' -> '^&' cho cmd.exe. Sau khi moi lenh
-- deu chay bang argv thi khong con shell nao de escape, va giu lai mot ham
-- ten "escape" khong con tac dung se de gay hieu nham la co bao ve.)

-- Ky tu KHONG BAO GIO duoc phep xuat hien nguyen ban trong URL (RFC 3986 goi la
-- "excluded"): khoang trang, " < > \ ^ ` { } | va moi ky tu dieu khien. URL that
-- se ma hoa chung thanh %XX. Do cung dung la tap ky tu dieu khien shell, nen
-- chan o day vua khong pha URL hop le vua bit duong tan cong.
-- Luu y: '&' va '%' KHONG bi chan vi chung hop le trong query string; an toan
-- cua chung do viec moi lenh deu chay bang argv (khong co shell) bao dam.
local URL_FORBIDDEN = '[%s"<>\\%^`{}|%c]'

-- Tra ve url neu an toan, nguoc lai tra ve nil + ly do.
local function safe_url(url, what)
    what = what or 'URL'
    if type(url) ~= 'string' or url == '' then
        return nil, what..' rong'
    end
    local bad = url:match(URL_FORBIDDEN)
    if bad then
        return nil, string.format('%s chua ky tu khong hop le (%q)', what, bad)
    end
    -- Chuoi bat dau bang '-' se bi moi cong cu CLI hieu la option. Vi du
    -- '--exec=calc.exe' cho yt-dlp hay '--player=cmd' cho streamlink deu chay
    -- duoc lenh tuy y du khong he co shell.
    if url:sub(1, 1) == '-' then
        return nil, what..' bat dau bang "-" nen se bi hieu la option'
    end
    return url
end

-- Link tu trang web chi duoc tro ra mang. Khong co scheme (hoac file://) thi
-- mpv hieu la duong dan tren may; tren Windows '//may-la/share/a.mkv' con lam
-- may tu dang nhap SMB vao may la, lo hash mat khau. edl://, memory://,
-- lavf://... boc duoc duong dan file ben trong nen cung khong co trong day.
local LINK_SCHEMES = {
    http=true, https=true, ytdl=true,
    hls=true, dash=true, httpstream=true,               -- streamlink
    rtmp=true, rtmps=true, rtsp=true, rtsps=true, srt=true,
}

local function safe_link(url, what)
    local ok, why = safe_url(url, what)
    if not ok then return nil, why end
    local scheme = url:match('^(%a[%w+.-]*)://[^/]')
    if not scheme or not LINK_SCHEMES[scheme:lower()] then
        return nil, (what or 'URL')..' khong phai link mang duoc phep'
    end
    return url
end

-- iptv() luu playlist tu mang vao file tam, nen mpv coi no la playlist tren may
-- va KHONG chan file:// hay \\may-la\share ben trong nhu khi mo thang tu mang.
-- Vi vay loc o day: moi muc (va URI="..." trong the HLS, VD #EXT-X-KEY) duoc
-- ghep thanh URL day du theo dia chi playlist roi phai qua safe_link().
-- Tra ve noi dung da loc (nil neu khong con muc nao) va so dong bi bo.
local function safe_playlist(text, url)
    local scheme, host, path = url:match('^(%a[%w+.-]*)://([^/?#]+)([^?#]*)')
    if not scheme then return nil, 0 end
    scheme = scheme:lower() == 'http' and 'http:' or 'https:'
    local origin = scheme..'//'..host
    local dir = path:match('^.*/') or '/'

    local function resolve(link)
        link = link:gsub(' ', '%%20')
        if link:find('^%a[%w+.-]*://') then
            -- da la URL day du
        elseif link:sub(1, 2) == '//' then
            link = scheme..link
        elseif link:sub(1, 1) == '/' then
            link = origin..link
        else
            link = origin..dir..link
        end
        return (safe_link(link, 'muc trong playlist'))
    end

    -- ffmpeg mo ca cac URI="..." nay. data: la khoa nam san trong playlist,
    -- khong mo gi ca. URI khong co dau nhay la sai chuan nen bo ca dong.
    local function tag(line)
        local ok = not line:find('URI=[^"]') and not line:find('URI=$')
        line = line:gsub('URI="([^"]*)"?', function(value)
            local link = value
            if not value:find('^data:') or value:find(URL_FORBIDDEN) then
                link = resolve(value)
            end
            if not link then ok = false; return end
            return 'URI="'..link..'"'
        end)
        return ok and line or nil
    end

    -- Dong dau luon la #EXTM3U, de mpv khong nhan nham thanh dinh dang khac
    -- (EDL, ffconcat...) ma bo loc nay khong hieu.
    local out, entries, dropped = {'#EXTM3U'}, 0, 0
    text = text:gsub('^\239\187\191', ''):gsub('%z', '')
    for line in text:gmatch('[^\r\n]+') do
        line = line:match('^%s*(.-)%s*$')
        if line ~= '' and line ~= '#EXTM3U' then
            local is_tag = line:sub(1, 1) == '#'
            local kept
            if is_tag then kept = tag(line) else kept = resolve(line) end
            if kept then
                out[#out + 1] = kept
                if not is_tag then entries = entries + 1 end
            else
                dropped = dropped + 1
            end
        end
    end
    if entries == 0 then return nil, dropped end
    return table.concat(out, '\n')..'\n', dropped
end

local function reject(reason)
    msg.error('tu choi: '..tostring(reason))
    mp.osd_message('protocol_hook: tu choi URL khong an toan', 4)
end

-- Chay chuong trinh ngoai bang argv. `run` cua mpv thuc thi truc tiep, KHONG
-- qua shell, nen moi phan tu trong args den chuong trinh dich nguyen ven --
-- khong con quoting hay ky tu dieu khien nao duoc dien giai.
-- mpv thuong nhung LuaJIT (unpack la global, Lua 5.1) nhung cung co ban dung
-- Lua 5.2+ (table.unpack). Nhan ca hai.
local unpack = unpack or table.unpack

local function run(args)
    -- Only the executable name, never the path, URL, proxy or arguments.
    msg.info('run: '..(args[1]:match('[^/\\]+$') or 'external tool'))
    mp.commandv('run', unpack(args))
end

local function livestreamer(url, referer, proxy, hls)
    local args = {}
    args[#args + 1] = tool('streamlink/bin/streamlink.exe', 'streamlink')
    args[#args + 1] = url
    args[#args + 1] = stream_quality
    local conf = streamlink_conf()
    if conf then
        args[#args + 1] = '--config='..conf
    end
    if (hls == true) then
        args[#args + 1] = '--player-args=--demuxer-lavf-format=mpegts'
    end
    if proxy ~= false then
        args[#args + 1] = '--http-proxy='..proxy..'/'
    end
    if referer ~= '' then
        args[#args + 1] = '--http-header=Referer='..referer
    end
    run(args)
end

-- profiles.conf bat cookie Brave cho YouTube bang profile-cond tren `path`,
-- ma link tu trinh duyet co path la mpv://..., nen profile do khong bao gio
-- bat. YouTube lai chan yt-dlp khong co cookie ("Sign in to confirm you're
-- not a bot"), mpv thoat ngay sau logo. Vi vay ap cookie o day, cho tung link.
local YOUTUBE_HOSTS = {
    ['youtube.com']=true, ['www.youtube.com']=true, ['m.youtube.com']=true,
    ['music.youtube.com']=true, ['youtu.be']=true,
}

local function youtube_cookies(link)
    local browser = options.youtube_cookies
    if browser == 'auto' then
        browser = osv == 'MacOS' and 'brave' or ''
    end
    if browser == '' or browser == 'no' then return nil end
    local host = (link:match('^https?://([^/:?#]+)') or ''):lower()
    if YOUTUBE_HOSTS[host] then return browser end
    return nil
end

-- Mot gia tri cho key-value list cua mpv: %do-dai%gia-tri giu nguyen dau
-- phay va dau ngoac kep (VD sub-lang="vi.*,en.*").
local function raw_options_string(raw)
    local parts = {}
    for k, v in pairs(raw) do
        v = tostring(v)
        parts[#parts + 1] = k..'=%'..#v..'%'..v
    end
    table.sort(parts)
    return table.concat(parts, ',')
end

-- opts.ytdl_raw (bang key -> value) la cac ytdl-raw-options rieng cua mot
-- muc. Doi sang dang mpv hieu: mot cap thi ytdl-raw-options-append, nhieu cap
-- thi ca danh sach da gop voi gia tri hien co.
local function per_file_options(opts)
    local raw = opts.ytdl_raw
    if not raw then return opts end
    local out = {}
    for k, v in pairs(opts) do
        if k ~= 'ytdl_raw' then out[k] = v end
    end
    local keys = {}
    for k in pairs(raw) do keys[#keys + 1] = k end
    if #keys == 1 then
        out['ytdl-raw-options-append'] = keys[1]..'='..raw[keys[1]]
    elseif #keys > 1 then
        local merged = {}
        for k, v in pairs(mp.get_property_native('ytdl-raw-options', {})) do merged[k] = v end
        for k, v in pairs(raw) do merged[k] = v end
        out['ytdl-raw-options'] = raw_options_string(merged)
    end
    return out
end

-- loadfile takes a map of per-entry options (mpv >= 0.38). Keep the
-- existing ytdl settings and subtitle list, including commas in their values.
local function queue_file(url, mode, opts)
    opts = per_file_options(opts)
    if next(opts) then
        mp.command_native({'loadfile', url, mode, -1, opts})
    else
        mp.commandv('loadfile', url, mode)
    end
end

-- In-place redirects and IPTV entries already have a current file. Use
-- file-local properties instead of changing the next file's defaults.
local function apply_current(opts)
    local prefix = 'file-local-options/'
    for name, value in pairs(opts) do
        if name == 'sub-files-append' then
            local files = {}
            for i, file in ipairs(mp.get_property_native('sub-files', {})) do files[i] = file end
            files[#files+1] = value
            mp.set_property_native(prefix..'sub-files', files)
        elseif name == 'ytdl_raw' then
            local raw = {}
            for k, v in pairs(mp.get_property_native('ytdl-raw-options', {})) do raw[k] = v end
            for k, v in pairs(value) do raw[k] = v end
            mp.set_property_native(prefix..'ytdl-raw-options', raw)
        else
            mp.set_property(prefix..name, value)
        end
    end
end

-- loadlist replaces the playlist, but unlike loadfile has no options
-- argument. Bind its settings only to the new, unique playlist entry IDs.
local iptv_entries = {}
-- Replaying a wrapper (reload or quality change) must not requeue its siblings.
local expanded_batches = {}

-- Thank to pTalent: https://voz.vn/t/tong-hop-nhung-addon-chat-cho-firefox-pc-mobile.682181/post-27975348
local function iptv(url, opts, hls)
    local url2 = '"'..url..'"'
    local playlist = false
    --if (url:find("hls://") == 1) then
    if (hls == true) then
        playlist = true
        --url = string.gsub(url, 'hls:', 'https:')
    end

    local curlpath = ''
    local mpvpath = ''
    local cmdcurl = ''
    local cmdmpv = ''
    local stdout = ''
    local stdfin = ''
    -- Khong duoc co khoang trang cuoi: day la phan tu argv[0], di thang
    -- vao execvp/CreateProcess chu khong qua shell de duoc cat bo.
    curlpath = tool('curl.exe', 'curl')
    mpvpath = tool('mpv.exe', 'mpv')

	-- Gioi han thoi gian: may chu khong tra loi se giu hook on_load, mpv dung im.
	local args = {curlpath, url, "-L", '-s', '--connect-timeout', '10', '--max-time', '30'}
	local p = mp.command_native{
		name = "subprocess",
		capture_stdout = true,
		playback_only = false,
		args = args
	}
	if not p or p.status ~= 0 then
        return reject('khong tai duoc playlist')
    end
	if p.stdout then
        local dropped
        stdout, dropped = safe_playlist(p.stdout, url)
        if dropped > 0 then
            msg.warn('bo '..dropped..' dong playlist khong tro ra mang')
        end
        if not stdout then return reject('playlist khong co link mang nao') end
        local dummy = temp_file('mpv-protocol-hook.m3u8')
        local f = io.open(dummy, 'w')
        if not f then return reject('khong tao duoc playlist tam') end
        f:write(stdout)
        f:close()

        opts.ytdl = 'no'
        if playlist then
            opts['prefetch-playlist'] = 'yes'
            opts['demuxer-lavf-format'] = 'mpegts'
            local result = mp.command_native({'loadlist', dummy, 'replace'})
            if result then
                iptv_entries = {}
                for _, item in ipairs(mp.get_property_native('playlist', {})) do
                    if item['playlist-path'] == dummy then iptv_entries[item.id] = opts end
                end
            end
        else
            queue_file(dummy, 'replace', opts)
        end
    end

    --cmdcurl = curlpath..' -L '..url2..' -o magicList.m3u8'
    --cmdmpv = mpvpath..' magicList.m3u8'
    --mp.command(cmdcurl)
    --mp.command(cmdmpv)
    --mp.commandv('loadfile', 'magicList.m3u8')
    --mp.command('quit')
end

local function mpv(url, referer, proxy, command)
    local args = {}
    args[#args + 1] = tool('mpv.exe', 'mpv')
    if proxy ~= false then
        args[#args + 1] = '--http-proxy='..proxy..'/'
    end
    if command then
        url = string.gsub(url, '?geometry', '?geometry2')
        args[#args + 1] = command
    end
    -- '--' de mpv khong hieu nham URL la option.
    args[#args + 1] = '--'
    args[#args + 1] = url
    run(args)
end

local function EA(url, referer, app)
    -- `app` do query string cua trang web quyet dinh, tuc la ten chuong trinh
    -- chay o day den tu ben ngoai. Chuyen sang argv khong giup gi cho viec do
    -- -- van la "trang bat ky chay chuong trinh bat ky" -- nen phai co
    -- allowlist. Mac dinh rong => tinh nang tat.
    if not allowed_apps[app] then
        reject('app khong nam trong allowed_apps '
            ..'(dat trong script-opts/protocol_hook.conf de bat)')
        return
    end
    run({app, url})
end

-- Tai ve bang yt-dlp. Ban cu goi 'run' (chay ngam, khong biet bao gio xong)
-- nen cua so mpv mo ra de trong, khong bao gi cho biet da tai xong hay loi.
-- Gio chay yt-dlp bang subprocess bat dong bo: bao OSD luc bat dau, luc xong
-- tung link (ten file) hoac loi, va neu mpv nay chi duoc mo ra de tai thi tu
-- thoat khi moi link da xong.
-- Luu y: dong cua so mpv trong luc dang tai se huy luot tai do.
local downloads = {active = 0, ok = 0, failed = 0, quit_after = false}

local function basename(path)
    return path:match('[^/\\]+$') or path
end

local function download_done()
    if downloads.active > 0 then return end
    local text
    if downloads.failed == 0 then
        text = 'Tai xong '..downloads.ok..' file'
    else
        text = 'Tai xong '..downloads.ok..', loi '..downloads.failed
    end
    mp.osd_message(text, 4)
    msg.info(text)
    if downloads.quit_after then
        -- De nguoi dung kip doc thong bao roi moi thoat.
        mp.add_timeout(downloads.failed == 0 and 3 or 8, function()
            mp.commandv('quit')
        end)
    end
    downloads.ok, downloads.failed = 0, 0
end

-- Ten file do trang web dat (title=), dung lam dau ten trong mau -o cua yt-dlp.
-- '/' va '\\' tao thu muc, '%' la cu phap cua mau, con '$' va '~' bi yt-dlp mo
-- rong thanh bien moi truong va thu muc nha: doi het thanh '_'. Dau cham dau ten
-- cung bo de khong ra file an hay '..'. Tra ve nil neu khong con gi.
local TITLE_MAX = 120 -- byte; ten file toi da 255, con cho [id] va duoi file

local function file_title(title)
    title = title:gsub('[%c/\\:*?"<>|%%$~]', '_'):gsub('^[%s.]+', '')
    if #title > TITLE_MAX then
        -- Khong cat giua mot ky tu UTF-8 (byte noi tiep la 0x80-0xBF).
        local cut = TITLE_MAX
        while cut > 0 and title:byte(cut + 1) >= 0x80 and title:byte(cut + 1) < 0xC0 do
            cut = cut - 1
        end
        title = title:sub(1, cut)
    end
    title = title:gsub('%s+$', '')
    return title ~= '' and title or nil
end

local function ytdl(url, referer, mode, title)
    local args = {}
    if osv == 'Windows' then
        args[#args + 1] = tool('yt-dlp.exe', 'yt-dlp')
        -- Ban cu dung 'cmd /c cd /d <cwd> && start yt-dlp.exe' chi de (a) luu
        -- vao <cwd> va (b) chay nen. '-P' lo viec (a) ma khong can shell.
        local dir = download_dir()
        if dir then
            args[#args + 1] = '-P'
            args[#args + 1] = dir
        end
        -- ffmpeg.exe canh mpv.exe: chi ro cho yt-dlp, neu khong no chi tai
        -- duoc ban ghep san (thuong la format 18, 360p).
        if is_file(cwd..'/ffmpeg.exe') then
            args[#args + 1] = '--ffmpeg-location'
            args[#args + 1] = cwd..'/ffmpeg.exe'
        end
    else
        -- Tren Linux ban cu khong doi thu muc, giu nguyen de khong thay doi
        -- noi file duoc tai ve.
        args[#args + 1] = 'yt-dlp'
    end
    -- Nhieu CDN tra 403 neu thieu Referer, giong khi phat bang play.
    if referer ~= '' then
        args[#args + 1] = '--add-headers'
        args[#args + 1] = 'Referer:'..referer
    end
    -- Playlist HLS thuong chi ten la index hay master, nen ten trang moi cho
    -- biet file nao la file nao.
    if title then
        args[#args + 1] = '-o'
        args[#args + 1] = title..' [%(id)s].%(ext)s'
    end
    if mode == 'audio' then
        args[#args + 1] = '-f'
        args[#args + 1] = 'ba'
        args[#args + 1] = '--extract-audio'
    end
    if detached_download then
        args[#args + 1] = '--'
        args[#args + 1] = url
        run(args)
        return
    end
    -- In duong dan file cuoi cung (ca khi file da co san) de bao ten file.
    args[#args + 1] = '--print'
    args[#args + 1] = 'after_move:filepath'
    args[#args + 1] = '--'
    args[#args + 1] = url

    downloads.active = downloads.active + 1
    mp.osd_message('Dang tai '..downloads.active..' link bang yt-dlp...'
        ..'\nDong cua so nay se huy tai.', 600)
    msg.info('run: '..basename(args[1]))
    mp.command_native_async({
        name = 'subprocess',
        args = args,
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
    }, function(success, res)
        downloads.active = downloads.active - 1
        res = res or {}
        local out = (res.stdout or ''):gsub('%s+$', '')
        if success and res.status == 0 then
            downloads.ok = downloads.ok + 1
            local file = out:match('([^\r\n]+)$')
            if file and downloads.active > 0 then
                mp.osd_message('Xong: '..basename(file), 3)
            end
            if file then msg.info('tai xong: '..basename(file)) end
        else
            downloads.failed = downloads.failed + 1
            -- Chi ma loi vao log (stderr co the chua URL ky so); dong loi cuoi
            -- hien tren OSD cho nguoi dung tu doc.
            msg.error('yt-dlp loi, status='..tostring(res.status))
            local last = (res.stderr or ''):gsub('%s+$', ''):match('([^\r\n]+)$')
            mp.osd_message('yt-dlp loi: '..(last or tostring(res.error_string or res.status)), 8)
        end
        download_done()
    end)
end

local function exec2(args)
    local ret = utils.subprocess({args = args})
    return ret.status, ret.stdout, ret
end

local function gallery(url, referer)
    local es, urls, result = exec2({"gallery-dl", "-g", url})
    if es ~= 0 or not urls or urls == '' then
        msg.error("failed to get album list.")
        mp.osd_message('gallery-dl: khong lay duoc danh sach anh', 4)
        return
    end
    mp.commandv("loadlist", "memory://" .. urls)
end

local IPC_PIPE = '\\\\.\\pipe\\mpvsocket'

local function ipc(url, mode)
    -- Ban cu: run cmd /c echo loadfile <url> <mode> >\\.\pipe\mpvsocket
    -- URL khong he duoc quote, nen chi mot dau '&' -- co trong hau het URL
    -- YouTube -- la cmd.exe cat lenh lam doi va chay ve sau nhu lenh rieng.
    -- Khong con di qua shell nua: mpv IPC nhan JSON tren named pipe, va
    -- format_json lo phan escape.
    local payload = utils.format_json({command = {'loadfile', url, mode}})
    if payload == nil then
        msg.error('khong tao duoc JSON cho IPC')
        return
    end
    local pipe, err = io.open(IPC_PIPE, 'w')
    if not pipe then
        msg.error('khong mo duoc IPC pipe '..IPC_PIPE..': '..tostring(err)
            ..' -- can chay mpv voi --input-ipc-server='..IPC_PIPE)
        return
    end
    pipe:write(payload..'\n')
    pipe:close()
end

local function piper(url, opts, proxy, hls)
    -- Ban cu chay: yt-dlp <opts> -o - <url> | mpv - <opts>
    -- Pipeline bat buoc phai co shell, va URL thi noi thang vao chuoi lenh.
    -- Khong the quote an toan: mp.command() tu boc dau nhay cua chuoi truoc khi
    -- cmd.exe kip nhin thay, con mpv thi quote argv theo quy uoc MSVC ma cmd.exe
    -- lai khong hieu. Nen bo han pipeline.
    --
    -- Thay vao do lay URL truc tiep bang 'yt-dlp -g' roi spawn mpv bang argv.
    -- Cach nay von da duoc dung san cho track audio (--audio-file=<url tu -g>),
    -- gio ap dung cho ca video de bo duoc shell.
    --
    -- KHAC BIET HANH VI: yt-dlp khong con lam nguoi tai nua, mpv tu keo URL
    -- truc tiep. URL tu -g co han su dung, nen video rat dai co the phai mo lai.
    local playlist = (hls == true)

    -- Let mpv's ytdl_hook resolve the original URL with the configured selector,
    -- audio, HTTP headers and browser settings, just like normal playback.
    -- Phat ngay trong tien trinh nay (hook nay chay truoc ytdl_hook), khong mo
    -- mpv thu hai: o ban Windows cai thuong, thu muc cau hinh (%APPDATA%\mpv)
    -- khong chua mpv.exe.
    local host = (url:match('^https?://([^/:?#]+)') or ''):lower()
    if host == 'youtu.be' or host == 'youtube.com' or host:match('%.youtube%.com$') then
        apply_current(opts)
        mp.set_property('stream-open-filename', url)
        return
    end

    local ytdlp = tool('yt-dlp.exe', 'yt-dlp')

    -- Resolve other sites as before.
    local function resolve()
        local args = {ytdlp}
        if proxy ~= false then
            args[#args + 1] = '--proxy'
            args[#args + 1] = proxy
        end
        args[#args + 1] = '-g'
        args[#args + 1] = '--'
        args[#args + 1] = url
        local p = mp.command_native{
            name = 'subprocess',
            capture_stdout = true,
            capture_stderr = true,
            playback_only = false,
            args = args,
        }
        local out = {}
        if p and p.status == 0 and p.stdout then
            for line in p.stdout:gmatch('[^\r\n]+') do
                local ok, why = safe_link(line, 'URL tu yt-dlp')
                if ok then
                    out[#out + 1] = ok
                else
                    msg.warn('bo qua '..tostring(why))
                end
            end
        else
            local status = p and tonumber(p.status)
            msg.error('yt-dlp -g that bai: '..(status and 'status '..status or 'khong chay duoc'))
        end
        return out
    end

    local urls = resolve()
    local videourl, audiourl = urls[1], urls[2]

    if not videourl then
        reject('yt-dlp khong tra ve URL nao dung duoc')
        return
    end

    local args = {}
    args[#args + 1] = tool('mpv.exe', 'mpv')
    if audiourl then
        args[#args + 1] = '--audio-file='..audiourl
    end
    if proxy ~= false then
        args[#args + 1] = '--http-proxy='..proxy
    end
    if playlist then
        args[#args + 1] = '--demuxer-lavf-format=mpegts'
    end
    args[#args + 1] = '--'
    args[#args + 1] = videourl
    run(args)
end

if ipcMode == true then
    local ipc = mp.get_property("input-ipc-server", "")
    if ipc ~= "" then
        ipcMode = false
    end
end

-- macOS can pass ACTION/BASE64 without a scheme. Do not interpret files
-- in the working directory as browser links, even if their names overlap.
local stripped_actions = {
    play=true, stream=true, ytdl=true, ytdla=true, mg=true, mpv69=true,
    ls69=true, mpva=true, mpvp=true, list=true, mpvi=true, mpvy=true,
}
local function stripped_mpv_link(path)
    local action, rest = path:match('^([%w_-]+)/(.+)$')
    if not action then return false end
    local payload, query = rest:match('^([^/]+)/(%?.*)$')
    payload = payload or rest
    if not payload:match('^[%w_-]+=*$') then return false end
    local params = query and parseqs(query)
    if not stripped_actions[action] and not (params and params.app) then return false end
    return not utils.file_info(path)
end

mp.add_hook("on_load", 1, function()
    local proxy = default_proxy
    if next(iptv_entries) then
        local pos = mp.get_property_number('playlist-playing-pos', -1)
        local id = pos >= 0 and mp.get_property_number('playlist/'..pos..'/id')
        if iptv_entries[id] then apply_current(iptv_entries[id]) end
    end
    local referer = ''
    local ourl = mp.get_property("stream-open-filename", "")
    local url = ourl
    local qs = {}
    local autopip = false
    local start = false
    local audio = false
    local playlist = false
    local pipe = false
    local hls = false
    -- macOS bo tien to "mpv://" cua link tu trinh duyet nen phai gan lai. Chi
    -- gan khi chuoi khong phai URL co scheme (https://...) hay duong dan tuyet
    -- doi: link/file mo tu terminal phai de mpv phat binh thuong.
    if osv == 'MacOS' and stripped_mpv_link(url) then
        url = 'mpv://'..url
    end
    if (url:find("mpv://") ~= 1) then
        return
    end
    --mp.set_property("stream-open-filename", "memory://")
    --mp.commandv('playlist-clear')
    --mp.commandv('playlist-remove', 'current')
    -- `ourl` la chuoi mpv://... nhan tu trinh duyet; no duoc chuyen tiep sang
    -- mpv()/ipc() nen phai qua cung mot bo loc.
    local ok, why = safe_url(ourl, 'mpv:// URL')
    if not ok then
        reject(why)
        return
    end

    local arr = split(url, '/')
    if arr[1] == 'mpv:' then
        if not arr[3] then
            reject('mpv:// thieu action hoac payload')
            return
        end
        url = atobUrl(arr[3])
        if (url:find("data:") == 1) then
            url = atobUrl(split(url, ',')[2])
            --print(url)
        end

        -- CHOT AN TOAN: `url` vua duoc giai base64 tu trang web, va tu day tro
        -- xuong no di vao moi ham spawn chuong trinh ngoai. Loc mot lan o day
        -- de moi nhanh dispatch phia sau deu duoc bao ve.
        -- Handlers Helper gui ca mot batch (nhieu link noi bang dau cach) trong
        -- mot payload, va moi nhanh ben duoi tu tach theo khoang trang. Kiem tra
        -- ca chuoi thi dau cach giua cac link da du de tu choi moi batch, nen
        -- kiem tra TUNG link roi noi lai bang mot dau cach. Trong batch, link
        -- nao cung phai co scheme (https://, hls://...): mot "tu" le nhu
        -- "calc.exe" hay "&&" khong phai link, va ca batch bi tu choi.
        local links = {}
        for link in url:gmatch('%S+') do
            local ok2, why2 = safe_link(link, 'URL da giai ma')
            if not ok2 then
                reject(why2)
                return
            end
            links[#links + 1] = link
        end
        if #links == 0 then
            reject('URL da giai ma rong')
            return
        end
        url = table.concat(links, ' ')

        if arr[4] then
            qs = parseqs(arr[4])
        end
        if qs['referer'] then
            referer = atobUrl(qs['referer'])
            local ok3, why3 = safe_url(referer, 'referer')
            if not ok3 then
                reject(why3)
                return
            end
        end
        local title
        if qs['title'] then
            title = file_title(atobUrl(qs['title']))
        end
        local subs
        if qs['subs'] then
            local ok4, why4 = safe_link(atobUrl(qs['subs']), 'phu de')
            if not ok4 then
                reject(why4)
                return
            end
            subs = ok4
        end
        if qs['autopip'] then
            autopip = true
            ourl = string.gsub(ourl, '?autopip=1', '')
        end
        if qs['hls'] then
            hls = true
        end
        if qs['start'] then
            start = qs['start']
        end
        if arr[2] == 'mpv69' then
            arr[2] = 'play'
            proxy = 'http://127.0.0.1:9966'
        end
        if arr[2] == 'ls69' then
            arr[2] = 'stream'
            proxy = 'http://127.0.0.1:9966'
        end
        if arr[2] == 'mpva' then
            arr[2] = 'play'
            audio = true
        end
        if arr[2] == 'mpvp' or arr[2] == 'list' then
            arr[2] = 'play'
            playlist = true
        end
        if arr[2] == 'mpvi' then
            arr[2] = 'play'
            autopip = true
        end
        if arr[2] == 'mpvy' then
            arr[2] = 'play'
            pipe = true
        end
        if arr[2] == 'ytdla' then
            arr[2] = 'ytdl'
            audio = true
        end
        if arr[2] == 'play' then
            local function item_options(first, link)
                local opts = {}
                local raw = {}
                if referer ~= '' then opts.referrer = referer end
                if proxy then
                    opts['http-proxy'] = proxy..'/'
                    raw.proxy = proxy
                end
                local cookies = link and youtube_cookies(link)
                if cookies then raw['cookies-from-browser'] = cookies end
                if next(raw) then opts.ytdl_raw = raw end
                if audio then opts.vid = 'no' end
                if first and start then opts.start = start end
                if first and subs then opts['sub-files-append'] = subs end
                return opts
            end
            if ipcMode == false then
                if #links > 1 and not playlist then
                    local pos = mp.get_property_number('playlist-playing-pos', -1)
                    local id = pos >= 0 and mp.get_property_number('playlist/'..pos..'/id')
                    if id and expanded_batches[id] then
                        links = {links[1]}
                    elseif id then
                        expanded_batches[id] = true
                    end
                end
                if pipe == true then
                    -- piper() chi nhan mot URL: link dau phat ngay, cac link
                    -- con lai cua batch xep vao playlist cua mpv nay.
                    piper(links[1], item_options(true, links[1]), proxy, hls)
                    for i = 2, #links do
                        queue_file(links[i], 'append', item_options(false, links[i]))
                    end
                    return
                end
                if qs['geometry'] and nogeometry == false then
                    -- Chi cho phep dang WxH[+X+Y] / phan tram, de gia tri nay
                    -- khong bien thanh mot option mpv khac.
                    if not qs['geometry']:match('^[%d%%xX%+%-:%.]+$') then
                        reject('geometry khong hop le')
                        return
                    end
                    mpv(ourl, referer, proxy, '--geometry='..qs['geometry'])
                    return
                end
                if autopip == true then
                    ipc(ourl, 'replace')
                else
                    for i, link in ipairs(links) do
                        if playlist then
                            iptv(link, item_options(i == 1, link), hls)
                        elseif i == 1 then
                            -- Redirect the wrapper itself, never append it as a
                            -- media entry (a failed mpv:// open or a replay loop).
                            apply_current(item_options(true, link))
                            mp.set_property('stream-open-filename', link)
                        else
                            queue_file(link, 'append', item_options(false, link))
                        end
                    end
                end
            else
                ipc(ourl, 'append-play')
            end
        elseif arr[2] == 'stream' then
            for link in string.gmatch(url, "[^%s]+") do
                livestreamer(link, referer, proxy, hls)
            end
            --livestreamer(url, referer)
        elseif arr[2] == 'ytdl' then
            local standalone = mp.get_property_number('playlist-count', 1) <= 1
            if standalone and not detached_download then
                downloads.quit_after = true
                mp.set_property('idle', 'yes')
                mp.set_property('force-window', 'yes')
            end
            for _, link in ipairs(links) do
                ytdl(link, referer, audio and 'audio' or 'video', title)
            end
            -- Hand off the entire batch before closing a download-only window.
            if standalone and options.quit_after_ytdl == 'yes' then
                mp.commandv('quit')
            end
        elseif arr[2] == 'mg' then
            for link in string.gmatch(url, "[^%s]+") do
                gallery(link, referer)
            end
            --ytdl(url, referer, 'audio')
        elseif qs['app'] then
            for link in string.gmatch(url, "[^%s]+") do
                local app = qs['app']
                app = atobUrl(app)
                EA(link, referer, app)
            end
            --local app = qs['app']
            --app = atobUrl(app)
            --EA(url, referer, app)
        end
    end
end)

