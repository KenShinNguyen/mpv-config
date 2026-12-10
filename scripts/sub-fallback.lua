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

local function is_timedtext(url)
    return type(url) == 'string' and url:find('/api/timedtext', 1, true) ~= nil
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

local function next_track(tracks)
    for _, want in ipairs(mp.get_property_native('options/slang') or {}) do
        for _, t in ipairs(tracks) do
            if not failed[t.id] and lang_matches(t.lang, want) then
                return t
            end
        end
    end
    return nil
end

local function on_log(e)
    if e.prefix ~= 'stream' then return end
    -- text cua log-message co ky tu xuong dong o cuoi
    local url = e.text:gsub('%s+$', ''):match('^Failed to open (.-)%.?$')
    if not is_timedtext(url) then return end

    local current = tonumber(mp.get_property('sid'))
    if not current then return end -- dang tat phu de

    local tracks = sub_tracks()
    local bad = failed_track(url, tracks)
    if bad ~= current then return end -- hong o track khong dang hien
    failed[bad] = true

    local nxt = next_track(tracks)
    if nxt then
        msg.info(string.format('phu de %d tai hong, chuyen sang %d (%s)', bad, nxt.id, tostring(nxt.lang)))
        mp.set_property('sid', nxt.id)
        mp.osd_message(string.format('Phụ đề lỗi, chuyển sang: %s', nxt.title or nxt.lang or nxt.id), 3)
    else
        msg.info('khong con phu de nao tai duoc, tat phu de')
        mp.set_property('sid', 'no')
        mp.osd_message('Không tải được phụ đề nào', 3)
    end
end

mp.register_event('file-loaded', function() failed = {} end)
mp.enable_messages('warn')
mp.register_event('log-message', on_log)
