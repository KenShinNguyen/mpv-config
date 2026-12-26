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
