-- sub-fallback.lua: phu de YouTube tai hong thi tu chuyen sang phu de ke tiep.
--
-- Vi sao can: mpv.conf de slang=vi,vie,en,eng, nen video tieng Anh se chon ban
-- dich tu dong sang tieng Viet (link timedtext co tlang=vi). YouTube hay tra
-- HTTP 429 Too Many Requests cho ban dich nay, va mpv khong tu chon track
-- khac: phu de cu de trong. Script nay nghe log "Failed to open ...timedtext",
-- danh dau track do la hong roi chon track ke tiep theo dung thu tu slang.
--
-- Khong co phim tat. Chi dung vao phu de lay tu YouTube (link /api/timedtext).

local msg = require 'mp.msg'

-- id cac track phu de da tai hong trong file hien tai
local failed = {}
local last429
local cooldown = 'user-data/mpv/sub-429-until'
local function cooling()
    return mp.get_property_number(cooldown, 0) > mp.get_time()
end

-- Only adjust the default subtitle request, before ytdl_hook. Keep explicit
-- user selectors and the rest of the file-local options (including Brave).
mp.add_hook('on_load', 7, function()
    failed, last429 = {}, nil
    if not cooling() then return end
    local host = mp.get_property('path', ''):lower():gsub('^ytdl://', ''):match('^https?://([^/]+)/')
    if not host or not (host == 'youtu.be' or host == 'youtube.com' or host:match('%.youtube%.com$')) then return end
    local raw = mp.get_property_native('ytdl-raw-options', {})
    local key = raw['sub-lang'] and 'sub-lang' or 'sub-langs'
    if raw[key] ~= 'vi.*,en.*' then return end
    raw[key] = 'vi-orig,en-orig,en'
    mp.set_property_native('file-local-options/ytdl-raw-options', raw)
end)

local function is_timedtext(url)
    return type(url) == 'string' and (url:match('^https?://www%.youtube%.com/api/timedtext%?')
        or url:match('^https?://youtube%.com/api/timedtext%?')) ~= nil
end

local function sub_tracks()
    local out = {}
    for _, t in ipairs(mp.get_property_native('track-list') or {}) do
        if t.type == 'sub' then out[#out + 1] = t end
    end
    return out
end

-- lang 'en-orig' / 'en-US' khop voi slang 'en'
local function lang_matches(lang, want)
    if type(lang) ~= 'string' then return false end
    lang, want = lang:lower(), want:lower()
    return lang == want or lang:sub(1, #want + 1) == want .. '-'
end

-- Track bi hong: track co external-filename chua dung URL trong log; neu khong
-- tim thay thi la track dang chon (mpv chi mo phu de khi no duoc chon).
local function failed_track(url, tracks)
    for _, t in ipairs(tracks) do
        local f = t['external-filename']
        if type(f) == 'string' and (f == url or f:find(url, 1, true)) then
            return t.id
        end
    end
    return tonumber(mp.get_property('sid'))
end

local function next_track(tracks, limited)
    local function eligible(t)
        if failed[t.id] then return false end
        local src = t['external-filename'] or ''
        if limited and src:find('/api/timedtext', 1, true) then
            -- Do not chain more requests after an original also failed.
            if limited == 'all' or src:find('tlang=', 1, true) then return false end
        end
        return true
    end
    for _, want in ipairs(mp.get_property_native('options/slang') or {}) do
        for _, t in ipairs(tracks) do
            if eligible(t) and lang_matches(t.lang, want) then
                return t
            end
        end
    end
    return nil
end

-- mpv 0.42+ tai mang bang libcurl nen dong "HTTP error 429" den tu 'curl';
-- ban cu hon (hoac --curl-enabled=no) van la 'ffmpeg'.
local http_log = {ffmpeg = true, curl = true}

local function on_log(e)
    if http_log[e.prefix] and e.text:find('HTTP error 429', 1, true) then
        last429 = mp.get_time()
        return
    end
    if e.prefix ~= 'stream' then return end
    -- text cua log-message co ky tu xuong dong o cuoi
    local url = e.text:gsub('%s+$', ''):match('^Failed to open (.-)%.?$')
    if not url then return end
    local limited = last429 and mp.get_time() - last429 <= 2
    last429 = nil
    if not is_timedtext(url) then return end

    local current = tonumber(mp.get_property('sid'))
    local secondary = tonumber(mp.get_property("secondary-sid"))

    local tracks = sub_tracks()
    local bad = failed_track(url, tracks)
    if not bad or (bad ~= current and bad ~= secondary) then return end
    failed[bad] = true

    if limited then
        mp.set_property_native(cooldown, mp.get_time() + 120)
        msg.warn('YouTube HTTP 429, tạm dừng tải bản dịch trong 120 giây')
    end
    if bad == secondary then
        mp.set_property('secondary-sid', 'no')
        mp.osd_message('Không tải được phụ đề phụ, giữ phụ đề chính', 3)
        return
    end
    local mode
    if limited or cooling() then
        mode = url:find('[?&]tlang=') and 'translations' or 'all'
    end
    local nxt = next_track(tracks, mode)
    if nxt then
        msg.info(string.format('phu de %d tai hong, chuyen sang %d (%s)', bad, nxt.id, tostring(nxt.lang)))
        if nxt.id == secondary then mp.set_property('secondary-sid', 'no') end
        mp.set_property('sid', nxt.id)
        local notice = limited and 'YouTube 429, tạm dừng dịch 120 giây. Chuyển sang ' or 'Phụ đề lỗi, chuyển sang '
        mp.osd_message(notice .. tostring(nxt.title or nxt.lang or nxt.id), 3)
    else
        msg.info('khong con phu de nao tai duoc, tat phu de')
        mp.set_property('sid', 'no')
        mp.osd_message(limited and 'YouTube 429, chờ 120 giây trước khi thử lại' or 'Không tải được phụ đề nào', 3)
    end
end

mp.register_event('file-loaded', function() failed = {} end)
mp.enable_messages('warn')
mp.register_event('log-message', on_log)
