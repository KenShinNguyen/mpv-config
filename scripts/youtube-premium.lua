-- Ctrl+y: chuyển video YouTube đang xem giữa bản DASH mặc định (tua mượt) và
-- bản 1080p "Premium" (format 616, bitrate ~4 lần, nhưng là HLS nên tua chậm,
-- tua xa dễ đứng hình). Mở lại video đúng vị trí đang xem. Chế độ giữ nguyên
-- cho các video mở sau đó cho tới khi bấm lại.
-- Bản 616 chỉ có khi cookie là tài khoản YouTube Premium; không có thì
-- yt-dlp tự rơi về bản DASH như thường.

local default_format = nil
local premium = false

local function is_remote(path)
    return path and (path:find("^https?://") or path:find("^ytdl://"))
end

local function toggle()
    local path = mp.get_property("path")
    if default_format == nil then
        default_format = mp.get_property("ytdl-format", "")
    end
    premium = not premium
    if premium then
        mp.set_property("ytdl-format",
            "(bestvideo[protocol=https][height>1080]/616/bestvideo[protocol=https])"
            .. "+bestaudio[protocol=https]/" .. default_format)
        mp.osd_message("YouTube: bản Premium 1080p (616) — tua chậm hơn")
    else
        mp.set_property("ytdl-format", default_format)
        mp.osd_message("YouTube: bản DASH mặc định")
    end
    if not is_remote(path) then return end
    local pos = mp.get_property_number("time-pos")
    local opts = {}
    if pos then opts.start = string.format("%.3f", pos) end
    mp.command_native({ name = "loadfile", url = path, flags = "replace", options = opts })
end

mp.add_key_binding(nil, "toggle", toggle)
