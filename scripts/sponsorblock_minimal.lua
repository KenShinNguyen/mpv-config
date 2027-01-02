-- sponsorblock_minimal.lua
--
-- This script skips sponsored segments of YouTube videos
-- using data from https://github.com/ajayyy/SponsorBlock
--
-- LOCAL MODIFICATIONS (upstream: https://codeberg.org/jouni/mpv_sponsorblock_minimal)
-- Giữ lại khi cập nhật từ upstream:
--   1. skip_ads() và toggle() kiểm tra `ranges` trước khi dùng.
--   2. end_file() luôn dọn state, kể cả khi ON == false.
--   3. Key binding đăng ký một lần lúc load, không đăng ký trong callback fetch.
--   4. Chỉ lấy ID từ link YouTube, không đoán từ tên tệp trên máy.
--   5. Tải chạy nền, tối đa 10 giây, và bỏ kết quả của video đã đóng.
--   6. Mặc định chỉ gửi 4 ký tự đầu của SHA-256 thay vì ID video. SHA-256 tính
--      bằng Lua vì Windows không có sha256sum.

local opt = require 'mp.options'
local utils = require 'mp.utils'

local ON = false
local ranges = nil
-- Lượt tải đang chờ. Mỗi video một bảng mới, để nhận ra kết quả đến muộn.
local request = nil

local options = {
	server = "https://sponsor.ajay.app/api/skipSegments",

	-- Categories to fetch and skip
	categories = '"sponsor"',

	-- "true" gửi 4 ký tự đầu của SHA-256 (máy chủ trả về mọi video trùng đoạn
	-- đó, script tự lọc). Giá trị khác gửi thẳng ID video.
	hash = "true"
}

opt.read_options(options)

function skip_ads(name,pos)
	if pos and ranges then
		for _, i in pairs(ranges) do
			local v = i.segment[2]
			if i.segment[1] <= pos and v > pos then
				--this message may sometimes be wrong
				--it only seems to be a visual thing though
				mp.osd_message(("[sponsorblock] skipping forward %ds"):format(math.floor(v-pos)))
				--need to do the +0.01 otherwise mpv will start spamming skip sometimes
				--example: https://www.youtube.com/watch?v=4ypMJzeNooo
				mp.set_property("time-pos",v+0.01)
				return
			end
		end
	end
end

-- YouTube và các trang phát lại video YouTube (cùng danh sách với http-ytproxy).
local hosts = {"youtube.com", "youtu.be", "youtube-nocookie.com",
	"yewtu.be", "piped.video", "piped.kavin.rocks", "yt.artemislena.eu"}

local function is_youtube(host)
	if host:find("invidious", 1, true) then return true end
	for _, domain in ipairs(hosts) do
		if host == domain or host:sub(-#domain - 1) == "." .. domain then return true end
	end
	return false
end

-- Trả về ID video, hoặc nil nếu không phải link YouTube. Không đoán ID từ tên
-- tệp: phần tên đó sẽ bị gửi tới máy chủ SponsorBlock.
local function video_id(url)
	url = url:gsub("^%s+", "")
	local wrapped = url:match("^ytdl://(.+)$")
	if wrapped then url = wrapped:find("://", 1, true) and wrapped or "https://" .. wrapped end
	local id
	local host, rest = url:match("^https?://([^/?#]+)(.*)$")
	if host then
		host = host:lower():gsub("^.*@", ""):gsub(":%d+$", "")
		if not is_youtube(host) then return nil end
		if host == "youtu.be" then
			id = rest:match("^/([%w_-]+)")
		else
			id = rest:match("^/watch[^#]*[?&]v=([%w_-]+)")
				or rest:match("^/embed/([%w_-]+)")
				or rest:match("^/shorts/([%w_-]+)")
				or rest:match("^/live/([%w_-]+)")
				or rest:match("^/v/([%w_-]+)")
		end
	end
	return id and #id == 11 and id or nil
end

-- SHA-256 cho chuỗi ngắn hơn 56 byte (một khối). Chỉ dùng số học để chạy được
-- trên cả LuaJIT lẫn Lua 5.2. Trả về 8 ký tự hex đầu.
local K = {
	0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
	0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
	0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
	0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
	0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
	0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
	0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
	0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2,
}

local function bitwise(op)
	return function(a, b)
		local result, place = 0, 1
		while a > 0 or b > 0 do
			local x, y = a % 2, b % 2
			if op(x, y) then result = result + place end
			a, b, place = (a - x) / 2, (b - y) / 2, place * 2
		end
		return result
	end
end
local bxor = bitwise(function(x, y) return x ~= y end)
local band = bitwise(function(x, y) return x + y == 2 end)
local function shr(x, n) return math.floor(x / 2^n) end
local function ror(x, n) return shr(x, n) + (x % 2^n) * 2^(32 - n) end
local function xor3(a, b, c) return bxor(bxor(a, b), c) end

local function sha256_head(text)
	local block = text .. "\128" .. ("\0"):rep(55 - #text) .. ("\0"):rep(6)
		.. string.char(math.floor(#text * 8 / 256), #text * 8 % 256)
	local w = {}
	for i = 1, 16 do
		local a, b, c, d = block:byte(i * 4 - 3, i * 4)
		w[i] = ((a * 256 + b) * 256 + c) * 256 + d
	end
	for i = 17, 64 do
		local x, y = w[i - 15], w[i - 2]
		w[i] = (w[i - 16] + w[i - 7] + xor3(ror(x, 7), ror(x, 18), shr(x, 3))
			+ xor3(ror(y, 17), ror(y, 19), shr(y, 10))) % 2^32
	end
	local h0 = 0x6a09e667
	local a, b, c, d, e, f, g, h = h0, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
		0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
	for i = 1, 64 do
		local t1 = h + xor3(ror(e, 6), ror(e, 11), ror(e, 25))
			+ bxor(band(e, f), band(2^32 - 1 - e, g)) + K[i] + w[i]
		local t2 = xor3(ror(a, 2), ror(a, 13), ror(a, 22))
			+ xor3(band(a, b), band(a, c), band(b, c))
		h, g, f, e, d, c, b, a = g, f, e, (d + t1) % 2^32, c, b, a, (t1 + t2) % 2^32
	end
	local head = (h0 + a) % 2^32
	return ("%04x%04x"):format(math.floor(head / 65536), head % 65536)
end

function file_loaded()
	local path = mp.get_property("path", "")
	local referer = string.match(mp.get_property("http-header-fields", ""), "Referer:([^,]+)") or ""
	-- PURL: link gốc yt-dlp ghi vào tệp đã tải về.
	local purl = mp.get_property("metadata/by-key/PURL", "")
	local bare = path:match("^ytdl://([%w_-]+)$")
	local youtube_id = bare and #bare == 11 and bare
		or video_id(path) or video_id(referer) or video_id(purl)
	if not youtube_id then return end

	local args = {"curl", "-L", "-s", "--connect-timeout", "5", "--max-time", "10",
		"-G", "--data-urlencode", ("categories=[%s]"):format(options.categories)}
	local url = options.server
	if options.hash == "true" then
		url = ("%s/%s"):format(url, sha256_head(youtube_id):sub(1, 4))
	else
		table.insert(args, "--data-urlencode")
		table.insert(args, "videoID=" .. youtube_id)
	end
	table.insert(args, url)

	local current = {}
	request = current
	current.id = mp.command_native_async({
		name = "subprocess",
		capture_stdout = true,
		playback_only = false,
		args = args
	}, function(success, result)
		-- Đã chuyển sang video khác trong lúc chờ.
		if request ~= current then return end
		request = nil
		if not success or not result or result.status ~= 0 then
			mp.msg.warn("SponsorBlock: không tải được dữ liệu")
			return
		end
		local json = utils.parse_json(result.stdout or "")
		if type(json) ~= "table" then return end
		if options.hash == "true" then
			for _, i in pairs(json) do
				if i.videoID == youtube_id then
					ranges = i.segments
					break
				end
			end
		else
			ranges = json
		end
		if ranges then
			ON = true
			mp.observe_property("time-pos", "native", skip_ads)
		end
	end)
end

function end_file()
	-- Luôn dọn state, kể cả khi người dùng đã tắt bằng toggle (ON == false).
	-- Nếu return sớm ở đây, `ranges` của video trước còn lại; video sau không
	-- phải YouTube sẽ thoát sớm trong file_loaded() và giữ nguyên `ranges` cũ,
	-- nên bật lại sẽ skip nhầm timestamp của video khác.
	-- unobserve_property khi chưa observe là no-op nên gọi vô điều kiện được.
	mp.unobserve_property(skip_ads)
	if request and request.id then mp.abort_async_command(request.id) end
	request = nil
	ranges = nil
	ON = false
end

function toggle()
	if not ranges then
		mp.osd_message(request and "[sponsorblock] loading" or "[sponsorblock] no segments for this video")
		return
	end
	if ON then
		mp.unobserve_property(skip_ads)
		mp.osd_message("[sponsorblock] off")
		ON = false
	else
		mp.observe_property("time-pos", "native", skip_ads)
		mp.osd_message("[sponsorblock] on")
		ON = true
	end
end

-- Đăng ký một lần lúc load thay vì bên trong callback fetch: binding luôn tồn
-- tại và deterministic, còn việc "có dữ liệu hay không" do toggle() tự kiểm tra.
mp.add_key_binding("b", "sponsorblock", toggle)

mp.register_event("file-loaded", file_loaded)
mp.register_event("end-file", end_file)
