-- ytsub.lua — tải phụ đề tự động của YouTube
--
-- LOCAL MODIFICATIONS (upstream: https://github.com/Idlusen/mpv-ytsub)
-- Giữ lại khi cập nhật từ upstream:
--   1. cache_dir mặc định dùng `~~cache/` của mpv thay cho os.getenv("HOME")
--      (HOME thường không tồn tại trên Windows -> join_path(nil, ...) lỗi ngay
--      lúc load script, khiến toàn bộ script chết im lặng).
--   2. Tạo thư mục bằng mp.utils.mkdir / lệnh theo từng OS, không gọi thẳng
--      executable "mkdir" (trên Windows mkdir là builtin của cmd.exe).
--   3. sub-add dùng mp.commandv thay vì nối chuỗi, để đường dẫn có dấu cách
--      (C:\Users\Ten Co Dau\...) không làm hỏng lệnh.
--   4. Truyền cookie và proxy trong ytdl-raw-options của mpv cho yt-dlp, nếu
--      không thì video phát được mà phụ đề bị YouTube chặn.

local utils = require('mp.utils')
local log = require('mp.msg')
local input = require('mp.input')
local mp = require('mp')

local options = {
    source_lang = "en",
    load_autosub_binding = "alt+y",
    autoload_autosub_binding = "alt+Y",
    -- `~~cache/` là thư mục cache của mpv: ~/.cache/mpv tren Linux/macOS,
    -- %LOCALAPPDATA%\mpv\cache tren Windows. Ghi de duoc trong script-opts.
    cache_dir = "~~cache/ytsub",
}
require("mp.options").read_options(options)

-- Expand cả giá trị mặc định lẫn giá trị người dùng đặt trong script-opts,
-- nên `~/...` hay `~~/...` đều dùng được.
options.cache_dir = mp.command_native({"expand-path", options.cache_dir})

-- create cache directory for subtitles if it doesn't exist
local function ensure_dir(path)
    local res = utils.file_info(path)
    if res and res.is_dir then return true end

    -- mp.utils.mkdir chỉ có trên mpv mới. Nếu thiếu hoặc thất bại thì rơi
    -- xuống fallback bên dưới thay vì bỏ cuộc.
    if utils.mkdir and utils.mkdir(path) then return true end

    -- Fallback: "mkdir" không phải executable trên Windows, phải qua cmd.exe.
    local args = mp.get_property("platform") == "windows"
        and {"cmd", "/c", "mkdir", (path:gsub("/", "\\"))}
        or {"mkdir", "-p", path}
    local r = mp.command_native({
        name = "subprocess",
        args = args,
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
    })
    return r ~= nil and r.status == 0
end

if not ensure_dir(options.cache_dir) then
    log.warn("khong tao duoc thu muc cache: " .. tostring(options.cache_dir))
end

local function info(msg)
    mp.osd_message('ytsub : ' .. msg, 5)
end

local function cached(path)
    local stat = utils.file_info(path)
    return stat and stat.is_file and stat.size > 0
end

-- Đọc lúc tải, vì profile và protocol_hook đặt giá trị này riêng cho từng file.
local function access_args()
    local raw, args = mp.get_property_native("ytdl-raw-options") or {}, {}
    for _, name in ipairs({"cookies-from-browser", "cookies", "proxy"}) do
        if raw[name] and raw[name] ~= "" then
            table.insert(args, "--" .. name)
            table.insert(args, raw[name])
        end
    end
    return args
end

local function load_autosub(lang, id, primary)
    local base = utils.join_path(options.cache_dir, id)
    local file = base .. "." .. lang .. ".vtt"
    if not cached(file) then
        local cooldown = "user-data/mpv/sub-429-until"
        local wait = mp.get_property_number(cooldown, 0) - mp.get_time()
        if wait > 0 then
            info("YouTube 429, thử lại sau " .. math.ceil(wait) .. " giây")
            return false
        end
        local path = mp.get_property_native('user-data/mpv/ytdl/path') or 'yt-dlp'
        local args = {path, "--skip-download", "--sub-langs", lang, "--sub-format", "vtt",
            "--write-auto-subs", "--retries", "0", "-o", base}
        for _, arg in ipairs(access_args()) do table.insert(args, arg) end
        table.insert(args, "--")
        table.insert(args, id)
        local result = mp.command_native({
            name = "subprocess", capture_stderr = true, capture_stdout = true, args = args
        })
        if result and result.status ~= 0 and (result.stderr or ""):match("HTTP Error 429") then
            mp.set_property_native(cooldown, mp.get_time() + 120)
            info("YouTube 429, tạm dừng tải phụ đề trong 120 giây")
            return false
        end
        if not result or result.status ~= 0 or not cached(file) then
            info("Không tải được phụ đề " .. lang)
            return false
        end
    end

    local ok = mp.commandv("sub-add", file, primary and "select" or "auto", "youtube auto-sub", lang)
    if ok and not primary then
        -- Track IDs need not be consecutive.
        ok = false
        for _, track in ipairs(mp.get_property_native("track-list", {})) do
            if track.type == "sub" and track["external-filename"] == file then
                ok = mp.set_property_number("secondary-sid", track.id)
                break
            end
        end
    end
    info((ok and "Đã nạp " or "Không nạp được ") .. lang)
    return ok
end

local function ytsub(auto)
    local output = mp.get_property_native('user-data/mpv/ytdl/json-subprocess-result')
    local data = type(output) == "table" and type(output.stdout) == "string"
        and utils.parse_json(output.stdout)
    if type(data) ~= "table" or type(data.id) ~= "string" or not data.id:match("^[%w_-]+$") then
        return info("Không đọc được thông tin video")
    end
    local langs, original, source = {}, nil, nil
    if type(data.automatic_captions) == "table" then
        for lang, formats in pairs(data.automatic_captions) do
            if type(lang) == "string" and lang:match("^[%w_-]+$") and type(formats) == "table" then
                for _, format in ipairs(formats) do
                    if type(format) == "table" and format.ext == "vtt" then
                        table.insert(langs, lang)
                        if lang:match("%-orig$") then original = lang end
                        if lang == options.source_lang then source = lang end
                        break
                    end
                end
            end
        end
    end
    if #langs == 0 then return info("Không có phụ đề tự động VTT") end
    table.sort(langs)
    if auto then
        if not original and not source then return info("Thiếu phụ đề gốc và " .. options.source_lang) end
        local loaded = original and load_autosub(original, data.id, true)
        if source and (not loaded or original ~= source .. "-orig") then
            load_autosub(source, data.id, not loaded)
        elseif loaded and original ~= options.source_lang .. "-orig" then
            info("Đã nạp bản gốc, thiếu phụ đề " .. options.source_lang)
        end
    else
        input.select({
            prompt = "Select a language", items = langs,
            submit = function(i)
                if langs[i] then load_autosub(langs[i], data.id, true) end
            end,
        })
    end
end

mp.add_key_binding(options.load_autosub_binding, "load", function() ytsub(false) end)
mp.add_key_binding(options.autoload_autosub_binding, "auto", function() ytsub(true) end)

-- Vietnamese below, English above. Keep mpv's original selection until both
-- tracks exist. A second press cancels a pending download or restores it.
local previous, pending
local cooldown = "user-data/mpv/sub-429-until"
local function selection()
    return {
        sid = mp.get_property("sid", "no"), second = mp.get_property("secondary-sid", "no"),
        visible = mp.get_property("sub-visibility", "yes"),
        second_visible = mp.get_property("secondary-sub-visibility", "yes"),
    }
end

local function select_pair(pair)
    -- Release the secondary first so reversed track assignments also work.
    local function set(name, value)
        return mp.set_property("file-local-options/" .. name, tostring(value))
    end
    return set("secondary-sid", "no") and set("sid", pair.sid)
        and set("secondary-sid", pair.second) and set("sub-visibility", pair.visible)
        and set("secondary-sub-visibility", pair.second_visible)
end

local function language(code)
    local base = (code or ""):lower():match("^[a-z]+")
    return ({vie="vi", eng="en", vi="vi", en="en"})[base]
end

local function available()
    local ids, scores = {}, {}
    local cooling = mp.get_property_number(cooldown, 0) > mp.get_time()
    for _, track in ipairs(mp.get_property_native("track-list", {})) do
        local lang = track.type == "sub" and language(track.lang)
        local src = track["external-filename"] or ""
        local online = src:find("://", 1, true)
        if lang and not (cooling and src:find("/api/timedtext", 1, true)) then
            local score = online and 0 or 8
            if track.selected then score = score + 4 end
            if not src:find("tlang=", 1, true) then score = score + 2 end
            if track.lang:match("%-orig$") then score = score + 1 end
            if score > (scores[lang] or -1) then
                ids[lang], scores[lang] = track.id, score
            end
        end
    end
    return ids
end

local function activate(ids, saved)
    if not ids.vi or not ids.en then return info("Cần đủ hai phụ đề Việt và Anh") end
    if select_pair({sid=ids.vi, second=ids.en, visible="yes", second_visible="yes"}) then
        previous = saved
        info("Việt dưới · Anh trên")
    else
        select_pair(saved)
        info("Không chuyển được phụ đề")
    end
end

-- Prefer authored VTT over auto captions, then the original over a translation.
local function caption(data, wanted)
    for _, key in ipairs({"subtitles", "automatic_captions"}) do
        local best
        local source = type(data[key]) == "table" and data[key] or {}
        for code, formats in pairs(source) do
            if type(code) == "string" and code:match("^[%w_-]+$") and language(code) == wanted
                and type(formats) == "table" then
                for _, f in ipairs(formats) do
                    if type(f) == "table" and f.ext == "vtt" then
                        if code == wanted .. "-orig" then return code end
                        if not best or code == wanted or (best ~= wanted and code < best) then best = code end
                    end
                end
            end
        end
        if best then return best end
    end
end

local function cancel_pair()
    local job = pending
    pending = nil
    if job and job.request then mp.abort_async_command(job.request) end
end

local function bilingual()
    if pending then cancel_pair(); return info("Đã hủy tải phụ đề") end
    if previous then
        local saved = previous
        previous = nil
        return info(select_pair(saved) and "Đã khôi phục phụ đề" or "Không thể khôi phục phụ đề")
    end
    local saved, ids = selection(), available()
    if ids.vi and ids.en then return activate(ids, saved) end
    if not mp.get_property_bool("demuxer-via-network", false) then
        return info("Cần đủ hai phụ đề Việt và Anh")
    end
    local output = mp.get_property_native("user-data/mpv/ytdl/json-subprocess-result")
    local data = type(output) == "table" and type(output.stdout) == "string" and utils.parse_json(output.stdout)
    if type(data) ~= "table" or (data.extractor_key ~= "Youtube" and data.extractor ~= "youtube")
        or type(data.id) ~= "string" or not data.id:match("^[%w_-]+$") then
        return info("Cần đủ hai phụ đề Việt và Anh")
    end

    local base = utils.join_path(options.cache_dir, data.id)
    local missing, files = {}, {}
    for _, lang in ipairs({"vi", "en"}) do
        if not ids[lang] then
            local code = caption(data, lang)
            for _, candidate in ipairs({lang .. "-orig", lang, code}) do
                if cached(base .. "." .. candidate .. ".vtt") then code = candidate; break end
            end
            if not code then return info("Thiếu phụ đề " .. lang) end
            files[lang] = base .. "." .. code .. ".vtt"
            if not cached(files[lang]) then missing[#missing+1] = code end
        end
    end
    local function finish()
        local current = selection()
        if current.sid ~= saved.sid or current.second ~= saved.second
            or current.visible ~= saved.visible or current.second_visible ~= saved.second_visible then
            return info("Giữ lựa chọn phụ đề vừa thay đổi")
        end
        for _, file in pairs(files) do
            if not cached(file) then return info("Không tải đủ hai phụ đề") end
        end
        for lang, file in pairs(files) do
            if not available()[lang] then mp.commandv("sub-add", file, "auto", "YouTube " .. lang, lang) end
        end
        activate(available(), saved)
    end
    if #missing == 0 then return finish() end
    local wait = mp.get_property_number(cooldown, 0) - mp.get_time()
    if wait > 0 then return info("YouTube 429, thử lại sau " .. math.ceil(wait) .. " giây") end
    local job = {}
    pending = job
    info("Đang tải phụ đề Việt–Anh…")
    job.request = mp.command_native_async({
        name="subprocess", capture_stdout=true, capture_stderr=true, playback_only=true,
        args={mp.get_property_native("user-data/mpv/ytdl/path") or "yt-dlp",
            "--skip-download", "--no-playlist", "--sub-langs", table.concat(missing, ","),
            "--sub-format", "vtt", "--write-subs", "--write-auto-subs", "--retries", "0",
            "-o", base, "--", data.id},
    }, function(success, result)
        if pending ~= job then return end
        pending = nil
        if result and (result.stderr or ""):find("HTTP Error 429", 1, true) then
            mp.set_property_native(cooldown, mp.get_time() + 120)
            return info("YouTube 429, tạm dừng tải 120 giây")
        end
        if not success or not result or result.status ~= 0 then return info("Không tải đủ hai phụ đề") end
        finish()
    end)
end

mp.add_key_binding(nil, "bilingual", bilingual)
mp.register_event("end-file", function()
    cancel_pair()
    previous = nil
end)
