-- Ctrl+y: chuyển video YouTube đang xem giữa bản DASH mặc định (tua mượt) và
-- bản 1080p "Premium" (format 616, bitrate ~4 lần, nhưng là HLS nên tua chậm,
-- tua xa dễ đứng hình). Mở lại video đúng vị trí đang xem. Chế độ giữ nguyên
-- cho các video mở sau đó cho tới khi bấm lại.
-- Bản 616 chỉ có khi cookie là tài khoản YouTube Premium; không có thì
-- yt-dlp tự rơi về bản DASH như thường.
--
-- Không sửa option ytdl-format toàn cục: format được đặt riêng cho từng file
-- (file-local) trong hook on_load, chạy trước ytdl_hook (priority 10), nên
-- trạng thái hiển thị luôn khớp với bản thật sự được mở.

local premium = false

local function premium_format()
    return "(bestvideo[protocol=https][height>1080]/616/bestvideo[protocol=https])"
        .. "+bestaudio[protocol=https]/" .. mp.get_property("options/ytdl-format", "")
end

local function is_remote(path)
    return path and (path:find("^https?://") or path:find("^ytdl://"))
end

mp.add_hook("on_load", 8, function()
    if premium and is_remote(mp.get_property("path")) then
        mp.set_property("file-local-options/ytdl-format", premium_format())
    end
end)

local function toggle()
    premium = not premium
    mp.osd_message(premium and "YouTube: bản Premium 1080p (616) — tua chậm hơn"
                            or "YouTube: bản DASH mặc định")
    local path = mp.get_property("path")
    if not is_remote(path) then return end
    local opts = {}
    local pos = mp.get_property_number("time-pos")
    if pos then opts.start = string.format("%.3f", pos) end
    mp.command_native({ name = "loadfile", url = path, flags = "replace", options = opts })
end

mp.add_key_binding(nil, "toggle", toggle)
