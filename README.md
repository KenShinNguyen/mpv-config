# mpv configuration

[Bộ cài Firefox + mpv](SUITE.md) hỗ trợ chọn hồ sơ Firefox, cài mpv, thêm ytproxy và hoàn tác từng lần thay đổi.

Bộ cấu hình mpv cá nhân: giao diện [uosc](https://github.com/tomasklaen/uosc), thumbnail khi tua ([thumbfast](https://github.com/po5/thumbfast)), menu chuột phải đầy đủ, shaders nâng cấp chất lượng hình ảnh và nhiều script tiện ích.

> **Yêu cầu:** mpv **0.40+** (khuyến nghị bản mpv-git mới nhất). Cấu hình dùng các tính năng mới như `script-binding commands/open`, script built-in `positioning`, thuộc tính `clipboard/text` và `autocreate-playlist` — các bản mpv cũ sẽ không hoạt động đầy đủ.

![thumb](https://github.com/tuilakhanh/mpv-conf/assets/17153084/908b4514-d85f-4c99-b9c1-28245795ea94)

## Cài đặt

Clone repo này vào thư mục cấu hình của mpv:

| Hệ điều hành | Đường dẫn |
| --- | --- |
| Windows | `%APPDATA%\mpv` (hoặc `portable_config` cạnh `mpv.exe`) |
| Linux / macOS | `~/.config/mpv` |

```sh
git clone https://github.com/KenShinNguyen/mpv-config <thư-mục-cấu-hình-mpv>
```

Sau đó vào thư mục cấu hình và tạo tệp tùy chỉnh riêng (thiếu tệp này mpv vẫn chạy nhưng báo lỗi mỗi lần mở):

```sh
cp local.conf.example local.conf
```

Đặt mọi tùy chỉnh của bạn trong `local.conf` thay vì sửa `mpv.conf` hay `profiles.conf`. Tệp này được nạp sau cùng, git bỏ qua nó và trình cập nhật không ghi đè. Ví dụ, kể cả cách đổi trình duyệt lấy cookie, có trong [`local.conf.example`](local.conf.example).

Xem/tải phụ đề YouTube và phát URL cần có [yt-dlp](https://github.com/yt-dlp/yt-dlp) trong `PATH`.

### Cập nhật và khôi phục

[Trình cập nhật v1.2](tools/update/README.md) kiểm tra ba kho, cho xem trước các tệp thay đổi,
sao lưu và thử phát một khung hình bằng mpv. Dùng `--with-proxy` để cập nhật cả ytproxy.
Từ ba bản clone nằm cạnh nhau, chạy `python3 tools/update/manage.py check` để kiểm tra tương thích.

### macOS: cài mpv qua Homebrew

Nên dùng bản build của [deus0ww/homebrew-tap](https://github.com/deus0ww/homebrew-tap): có sẵn MoltenVK (cho profile
`gpu-api` tự chọn Vulkan), yt-dlp, libbs2b và rubberband (cho hai mục âm thanh ở dưới).

```sh
brew tap deus0ww/tap
brew install deus0ww/tap/mpv
```

Bản này xung đột với cask `stolendata-mpv`, gỡ cask đó trước nếu đã cài. Bản build được tối ưu cho CPU
của chính máy đang cài nên không chép sang máy khác được.

### Ghi chú cho macOS và MacBook M1

- Kiểm tra thư mục đang dùng bằng `echo "${MPV_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/mpv}"`. Sao lưu trước khi cập nhật. Nếu từng thêm `[youtube-auto-brave]` thủ công vào `mpv.conf`, bỏ khối cũ vì cấu hình mới đã có trong `profiles.conf`.
- Đăng nhập YouTube trong Brave. Khi mở link YouTube trên macOS, yt-dlp sẽ đọc cookie từ Brave, kể cả với video công khai. macOS có thể hỏi quyền Keychain. Nếu không dùng Brave hoặc muốn tự chọn từng lần, tắt profile `[youtube-auto-brave]` trong `local.conf` theo mẫu có sẵn.
- Thử `mpv "https://www.youtube.com/watch?v=ZBHTd3WU2To"`. Profile tự động nhận `youtube.com`, `www.youtube.com`, `m.youtube.com`, `music.youtube.com` và `youtu.be`. Khi chuyển sang tệp cục bộ hay trang khác, mpv khôi phục tùy chọn trước đó.
- [ytproxy và cách đo HLS trên M1](https://github.com/KenShinNguyen/mpv-http-ytproxy#macos-m1) được cập nhật riêng. Giữ thư mục `scripts/http-ytproxy` và khóa riêng trên máy. Không ép mã 616 khi yt-dlp không liệt kê định dạng này.

Để tạo ZIP cập nhật từ bản clone, chạy `python3 tools/update/package.py` trong thư mục kho rồi giải nén `mpv-M1.zip` bên ngoài thư mục cấu hình. Thoát mpv, chạy `Update-mpv.command` trong gói đã giải nén. Script nâng cấp mpv qua Homebrew trên Apple Silicon, sao lưu rồi cập nhật mọi tệp cấu hình đã đổi. Tệp trùng một phiên bản cũ trong lịch sử git được ghi đè, tệp bạn tự sửa được hỏi trước. `local.conf` chỉ được tạo khi chưa có. Vì vậy bản clone phải có đủ lịch sử. Nếu là shallow clone, chạy `git fetch --unshallow` trước. Với Windows 10 x64, thêm `--player <thư-mục-chứa-mpv.exe>` theo bản ghi trong `tools/update/README-Win10.txt`.

### Profile M1 và chọn luồng YouTube

Chọn một profile lúc mở mpv, ví dụ `mpv --profile=m1-balanced "<URL>"`.
Các profile này dùng cấu hình VideoToolbox đã có trên macOS. Các giới hạn
độ phân giải là ưu tiên, có thể nới khi không có luồng phù hợp.

| Profile | Ưu tiên | Cache phía trước |
| --- | --- | --- |
| `m1-balanced` | 1440p, tự chọn shader, về Balanced nếu mất ít nhất 6 khung hình trong một lượt đo 2 giây | 256 MiB |
| `m1-battery` | 1080p, Fast, tải trước tối đa một đoạn HLS | 128 MiB |
| `m1-quality` | 2160p, HighQuality | 512 MiB |
| `m1-4k` | 2160p, Balanced, DASH tự điều chỉnh tới 16 MiB | 512 MiB |
| `m1-live` | 1080p, Fast, ưu tiên HLS trực tiếp và đệm 5 giây | 64 MiB |

Script ưu tiên codec khác AV1 trong từng nhóm ngôn ngữ khi chọn profile M1.
Nếu chỉ có AV1, mpv vẫn có thể phát. Menu chất lượng và `--ytdl-format`
tùy chỉnh được ưu tiên. Các profile ngoài `m1-live` yêu cầu tải DASH tự điều
chỉnh khi có bản [ytproxy v1.3](https://github.com/KenShinNguyen/mpv-http-ytproxy)
đi kèm. Không có proxy, mpv vẫn chọn định dạng và phát trực tiếp.

Khi DASH VOD kẹt bộ đệm 6 giây trên macOS hoặc khi bật adaptive chunks,
ytproxy gửi mã mục playlist cho bộ chọn và thử mở lại tại vị trí đang xem.
Chế độ `auto` ưu tiên HLS ở lần thử đó. Nếu vẫn chọn DASH, mpv phát trực tiếp.
Dùng `--script-opts-append=youtube-auto-audio-transport=hls` để ưu tiên HLS
ngay từ đầu hoặc `...-transport=dash` để giữ thứ tự hình và tiếng rời trước.
Các lựa chọn vẫn giữ thứ tự tiếng gốc, Anh, Việt.

Chạy `sh tests/m1_smoke.sh` để kiểm tra nạp profile và thứ tự hook bằng mpv
với khung hình tổng hợp. Đo phát thật bằng `benchmark.py` trong mpv-http-ytproxy.

## Điểm nổi bật

- **gpu-api tự động theo hệ điều hành** (chế độ auto của mpv): Windows → `d3d11`, Linux → `vulkan`, macOS → `vulkan` qua MoltenVK, kèm HDR trên màn hình EDR (profile `macos` trong `profiles.conf`).
- **Auto Quality** mặc định tự chọn `HighQuality` hoặc `Balanced` theo độ phân giải và kích thước hiển thị.
- **Smart Streaming** tự kết nối lại tối đa 3 lần khi stream đang phát bị lỗi, giữ nguyên lựa chọn chất lượng.
- **Menu chuột phải** (uosc) chứa gần như toàn bộ chức năng: mở file/URL, playlist, track, shaders, screenshot, cắt video…
- **Ưu tiên ngôn ngữ**: audio Nhật → Việt → Anh, phụ đề Việt.
- **Âm thanh cho tai nghe** (menu Audio): crossfeed `bs2b` giảm mệt tai khi nghe nhạc stereo; `rubberband` giữ cao độ tốt hơn khi đổi tốc độ. Cần bản mpv/ffmpeg có libbs2b và rubberband (bản Homebrew ở trên có sẵn); bản thiếu chỉ báo lỗi khi bấm.
- Screenshot lưu tại `~/Pictures/mpv` (đổi trong `mpv.conf` nếu muốn).

## Phím tắt đáng chú ý

| Phím | Chức năng |
| --- | --- |
| `Chuột phải` / `Shift+m` | Mở menu |
| `Tab` | Ẩn/hiện giao diện |
| `→` | Bấm nhanh: tua tới 5s — Giữ: tua nhanh dần (evafast) |
| `Alt+p` | Bật/tắt cửa sổ nổi PiP và khôi phục thiết lập cửa sổ |
| `F9` | Bật/tắt bảng thông tin phát, độc lập với thống kê proxy ở F8 |
| `Ctrl+b` | Bật phụ đề Việt–Anh, bấm lại để khôi phục hoặc hủy tải |
| `Ctrl+r` | Tải lại mục hiện tại và bắt đầu lại bộ đếm thử kết nối |
| `Alt+y` / `Alt+Shift+y` | Nạp phụ đề YouTube tự động / chọn ngôn ngữ thủ công |
| `Alt+f` | Bật/tắt chế độ tua nhanh mà không cần giữ phím |
| `Ctrl+v` (macOS: `Cmd+v`) | Phát file/URL từ clipboard |
| `h` | Lịch sử phát (memo) |
| `Alt+s` | Bật/tắt bỏ qua đoạn quảng cáo YouTube (SponsorBlock). Chỉ gửi 4 ký tự đầu của mã băm, không gửi ID video |
| `-` / `y` | Chọn chất lượng video / audio (stream) |
| `Shift+w` | Cắt video thành WebM/WebP/GIF… |
| `Ctrl+Shift+s` | Cắt video lossless |
| `s` / `e` | Screenshot ra file / clipboard |
| `?` | Xem toàn bộ phím tắt |
| `` ` `` | Mở console |

Toàn bộ phím tắt nằm trong [`input.conf`](input.conf).

## Bảng thông tin phát

Nhấn **F9** hoặc mở **Miscellaneous → Playback dashboard**. Bảng hiển thị độ phân giải,
tốc độ khung hình, bộ giải mã, ngôn ngữ, preset, luồng phát, bộ đệm, số khung hình rớt
và số lần Smart Streaming đã thử kết nối lại. Tốc độ đọc bộ đệm là số liệu của mpv,
có thể bằng 0 khi bộ đệm đã đầy. Bảng dừng làm mới khi đóng hoặc kết thúc tệp.

![Bảng F9 với dữ liệu minh họa](docs/playback-dashboard.png)

Hình trên dùng dữ liệu mẫu. Đổi `scale` và `interval` trong
[`playback-dashboard.conf`](script-opts/playback-dashboard.conf) để chỉnh kích thước và
chu kỳ làm mới. Cài cùng bản mpv-http-ytproxy để thấy chế độ Adaptive hoặc Prefetch.

## Phụ đề Việt–Anh

Nhấn **Ctrl+b** hoặc chọn **Subtitles → Vietnamese + English** để bật đồng thời
tiếng Việt phía dưới và tiếng Anh phía trên. Bấm lại để trả về lựa chọn và trạng thái
ẩn/hiện trước đó. Các phím `r` / `t` chỉnh vị trí tiếng Việt, `R` / `T` chỉnh tiếng Anh.

- Với video cục bộ, cần có cả hai track được gắn mã ngôn ngữ. Có thể thêm phụ đề
  rời với tên như `film.vi.srt` và `film.en.srt`.
- Với YouTube, script dùng track có sẵn, tìm trong cache rồi mới yêu cầu yt-dlp
  tải VTT còn thiếu. Ưu tiên bản tác giả cung cấp. Không tự dịch khi thiếu ngôn ngữ.
- Trong lúc tải, bấm lại để hủy. Chuyển video sẽ hủy yêu cầu cũ. Khi bị HTTP 429,
  script ngừng tải thêm trong 120 giây và vẫn dùng được bản cục bộ.
- `Alt+y` và `Alt+Shift+y` giữ chức năng nạp phụ đề YouTube cũ.

## Chất lượng hình ảnh và kết nối

Trong **Video → Presets**, chọn **Auto** để dùng RAVU + CfL khi video có cạnh ngắn tối đa
1080 pixel và cả hai chiều đều được phóng lớn. Các trường hợp còn lại dùng Balanced.
Sau khi đổi kích thước cửa sổ, mpv đợi 0,3 giây rồi đánh giá lại. Chọn High Quality,
Balanced hoặc Fast để giữ lựa chọn thủ công đến khi chọn Auto hoặc mở lại mpv.
Chỉnh `enabled`, `max_height` và `resize_delay` trong `script-opts/auto-quality.conf`.
Auto chỉ điều chỉnh cách hiển thị, giữ nguyên chất lượng tải từ yt-dlp.
Shader bạn bật trong menu **Shaders** được giữ lại khi Auto đổi preset. Tự chọn High Quality,
Balanced hoặc Fast sẽ xóa các shader đó.

Khi phát qua mạng, mpv giữ tối đa 512 MiB đọc trước và 128 MiB đã phát. Muốn tua lại xa hơn
hoặc lưu đoạn dài bằng Streamsave mà không tải lại, tăng `demuxer-max-back-bytes` trong `local.conf`.

Khi rớt ít nhất 6 khung hình trong 2 giây, Auto giảm từng mức từ HighQuality
xuống Balanced rồi Fast. Sau 30 giây phát liên tục không rớt khung, Auto thử tăng
một mức. Lần thử sau đợi lâu hơn, tối đa 120 giây với cấu hình mặc định.
Tạm dừng, tua và chờ bộ đệm không tính vào thời gian ổn định. Chỉnh `drop_threshold`,
`recovery_seconds` hoặc tắt cơ chế này bằng `drop_guard=no`.

Khi Auto đang bật và Smart Streaming phải mở lại video YouTube có thời lượng
vì cạn bộ đệm, bộ chọn thử bậc thấp hơn trong các mức 1440p, 1080p, 720p và 480p.
Nếu không có định dạng phù hợp, bộ chọn vẫn thử luồng khác để tiếp tục phát.
Không phát sinh lượt tải lại riêng để đổi độ phân giải. Chọn thủ công bằng menu
chất lượng hoặc đặt định dạng cụ thể bằng `--ytdl-format` vẫn được ưu tiên.
Đặt `lower_on_stall=no` trong `script-opts/reload.conf` để tắt việc giảm độ phân giải.

Khi stream đang phát bị lỗi hoặc chờ bộ đệm 10 giây, mpv thử kết nối lại sau
2, 5 rồi 10 giây và báo nếu vẫn lỗi. Nếu bộ đệm đã ngừng tiến triển 20 giây,
mpv bắt đầu lịch thử ngay khi phải chờ dữ liệu. Bộ đếm đặt lại sau 30 giây
phát ổn định. Video có thời lượng xác định tiếp tục từ vị trí cũ, stream không
có thời lượng mở lại ở điểm trực tiếp. Tạm dừng hoặc chuyển mục sẽ hủy lần thử
đang chờ. File cục bộ và video kết thúc bình thường không tự tải lại.
Chỉnh `script-opts/reload.conf` để đổi thời gian (giây), số lần thử hoặc đặt
`enabled=no` để chỉ tải lại bằng phím tắt.

Trong **Audio → Downmix**, chuyển giữa 5.1 và 7.1 hoặc chọn Clear để gỡ riêng
Downmix. Crossfeed và Rubberband vẫn giữ nguyên. Khi dùng `Alt+y`, nếu chỉ có
một trong hai bản phụ đề VTT (bản gốc và ngôn ngữ `source_lang`, mặc định là
tiếng Anh), mpv nạp bản đó làm phụ đề chính.

### Auto Audio cho YouTube

`scripts/youtube-auto-audio.lua` ưu tiên bản gốc theo nhãn của yt-dlp, sau đó đến tiếng Anh và tiếng Việt. Trong từng nhóm, giữ thứ tự chất lượng của yt-dlp, thử video và tiếng rời trước rồi đến bản có tiếng như HLS. Nếu thiếu cả ba lựa chọn, script ưu tiên bản không ghi nhãn dubbed hoặc mô tả âm thanh, cuối cùng dùng lựa chọn mặc định để vẫn phát được. Nhãn thiếu hoặc sai có thể làm mpv chọn nhầm tiếng.

Script áp dụng cho link YouTube với cấu hình mặc định của kho. Định dạng cụ thể đặt bằng `--ytdl-format` hoặc menu chất lượng vẫn được ưu tiên. Tệp cục bộ giữ nguyên `alang`. Để tắt, chuyển tệp Lua này ra ngoài thư mục scripts và mở lại mpv. Chạy `python3 tests/youtube_audio_formats.py` với yt-dlp và LuaJIT để thử ngoại tuyến.

## Kiểm tra cấu hình

Chạy `sh tests/experience_smoke.sh` với mpv 0.40+ để kiểm tra phím tắt, phụ đề
song ngữ và khôi phục lựa chọn bằng video tổng hợp, không cần mạng.

mpv không báo lỗi khi cấu hình sai — nó chỉ ghi một dòng vào log rồi bỏ qua, nên
một phím tắt chết hay một option viết sai chính tả có thể nằm im rất lâu. Script
sau kiểm tra những trường hợp đó mà không cần cài mpv:

```sh
python3 tools/check-config.py   # tính nhất quán của cấu hình
python3 tools/check-lua.py      # cú pháp Lua (cần luajit)
python3 tools/check-tests.py    # test hành vi script (cần luajit)
python3 tests/youtube_audio_formats.py  # cần luajit và gói Python yt-dlp
```

`check-config.py` bắt: `script-binding` trỏ tới script không tồn tại,
`apply-profile` trỏ tới profile chưa định nghĩa, shader thiếu file, hai dòng
`input.conf` gán trùng phím (dòng sau lặng lẽ đè dòng trước), script có phím
mặc định bị `input.conf` chiếm mất nên không gọi được, và key sai chính tả hoặc
bị bọc dấu nháy trong `script-opts/*.conf` (`read_options` không bóc dấu nháy).

`check-lua.py` biên dịch thử mọi file trong `scripts/` bằng **LuaJIT** — đúng
runtime mà mpv nhúng. Script sai cú pháp không làm mpv báo lỗi ra màn hình, nó
chỉ bị bỏ qua, nên biểu hiện duy nhất là "phím tắt tự dưng không ăn".

`check-tests.py` chạy các file `tests/*_spec.lua`. Chúng nạp script thật với một
bộ giả lập API mpv tối thiểu ([`tests/mpv_stub.lua`](tests/mpv_stub.lua)) rồi
kiểm tra hành vi mà không cần mở mpv.

Ba lệnh đầu chạy tự động trong pull request và trên `master` qua GitHub Actions
([`.github/workflows/check-config.yml`](.github/workflows/check-config.yml)).

`sh tests/full_config_smoke.sh` nạp toàn bộ cấu hình và script bằng mpv thật, không cần
mạng hay màn hình. Lệnh này báo lỗi khi mpv đổi hoặc bỏ một tùy chọn, hoặc khi script hỏng
lúc nạp. CI chạy nó cùng hai bài `experience_smoke.sh` và `m1_smoke.sh`.

### Theo dõi bản gốc

Mỗi thứ Hai, [`upstream.yml`](.github/workflows/upstream.yml) thử cấu hình với bản mpv mới
nhất và tạo một issue nếu script hoặc shader gốc thay đổi. Workflow không tự sửa mã. Sau khi
xem và lấy phần cần thiết:

```sh
python3 tools/check-upstream.py            # xem lại danh sách
python3 tools/check-upstream.py --update   # ghi nhận đã xem, rồi commit tools/upstream.json
```

## Xử lý sự cố

### Phát stream (YouTube/URL) mất tiếng hoặc đứng hình

Hai biểu hiện hay đi cùng nhau: **không có tiếng** và **phát vài giây rồi
đứng hình**. Nguyên nhân nằm ở tầng tải stream, không phải ở audio device —
nếu file local vẫn phát bình thường thì loa/driver không có lỗi.

Lấy log verbose trước khi sửa bất cứ thứ gì:

```sh
mpv --terminal --msg-level=all=v "<URL>" > log.txt 2>&1
```

Mở `log.txt`, tìm `403 Forbidden`, `failed to load segment`, `audio EOF reached`.

**Nguyên nhân 1 — yt-dlp lấy được URL nhưng URL bị YouTube chặn.** Dấu hiệu:

```
stream: Failed to open ...itag=251        ← audio 403 ngay request đầu
timeline: failed to load segment
cplayer: audio EOF reached                 ← mất tiếng hoàn toàn
ffmpeg: https: Will reconnect at 10485760 ... 403 Forbidden
mkv: EOF reached                           ← video chạy hết chunk 10MB rồi đứng
```

Không thể xác định nguyên nhân của 403 chỉ từ trình duyệt đang dùng hoặc tên client.
Thử cùng một URL với `yt-dlp --ignore-config -F "<URL>"` để xem định dạng mà
yt-dlp nhìn thấy; lệnh này chỉ liệt kê định dạng, không kiểm tra được việc tải
các đoạn media. So sánh với log của `mpv -v "<URL>"` để phân biệt lỗi đọc cookie,
lỗi trích xuất và lỗi tải đoạn media. `protocol_hook` không ghi nội dung URL, đối số
hay stderr của yt-dlp vào log của script, nhưng mpv, FFmpeg hoặc script khác vẫn
có thể ghi chúng. Chỉ chia sẻ vài dòng liên quan sau khi che cookie, URL media
có chữ ký và đường dẫn hồ sơ cá nhân.

Windows giữ mặc định lấy cookie từ Firefox. macOS tự chọn Brave cho YouTube.
Trên Linux hoặc khi đã tắt tự động, đăng nhập Brave rồi chạy `mpv --profile=youtube-brave "<URL>"`. Không đưa
cookie hoặc đường dẫn profile cá nhân vào repo.

**Nguyên nhân 2 — script proxy tự thêm (VD `http-ytproxy`).** Nếu log có:

```
http_ytproxy: Starting subprocess: [...\http-ytproxy.exe ...]
cplayer: Set property: http-proxy="http://127.0.0.1:6954"
```

thì proxy đó đang đứng giữa và có thể tự nó trả 403. Repo này **không** chứa
script nào như vậy — nếu có là do tự thêm vào `scripts/`. Với `http-ytproxy`,
tắt thử cho một lần chạy bằng `mpv --script-opts=http-ytproxy=no <URL>`; với
script khác, đổi tên thư mục script đó (thêm hậu tố bất kỳ) rồi mở lại mpv.

Bản `http-ytproxy` mới chỉ đặt `http-proxy` cho riêng file YouTube đang phát
(file-local), nên file local hay stream khác phát sau đó không còn đi qua proxy.
Tuỳ chọn có thể đặt trong `script-opts/http-ytproxy.conf` (VD `chunk-size=`,
`extra-hosts=` cho instance Invidious/Piped riêng) — file này không có trong repo
vì script cài ở `scripts/http-ytproxy/` (đã gitignore). Lưu ý: tắt proxy mà log
vẫn còn `403 Forbidden` thì proxy không phải thủ phạm, quay lại nguyên nhân 1.

**mpv 0.42 trở lên** tải web bằng libcurl, tự thử lại khi mất kết nối và chia nhỏ yêu cầu
theo mức yt-dlp đề nghị. Vì vậy có thể không còn cần `http-ytproxy`. Cách so sánh: phát cùng
một video hai lần, lần sau thêm `--script-opts=http-ytproxy=no`, tua vài lần và xem bảng
**F9**. Nếu không khác nhau thì có thể bỏ proxy.

> Đừng ép `extractor-args="youtube:player_client=..."` theo phỏng đoán — chọn
> sai client có thể khiến yt-dlp không lấy được stream nào cả. Chỉ dùng khi log
> chỉ rõ client hiện tại bị chặn và bạn biết client thay thế nào còn chạy được.

## Bảo mật: scheme `mpv://`

[`scripts/protocol_hook.lua`](scripts/protocol_hook.lua) đăng ký `mpv://` làm
protocol handler, nghĩa là **URL đi thẳng từ trình duyệt vào script**. Mọi lệnh
ngoài trong script đều chạy bằng argv (`run` của mpv thực thi trực tiếp, không
qua shell), và URL được lọc ngay tại `on_load` hook.

Link và phụ đề (`subs=`) phải là link mạng (`https`, `http`, `ytdl`, `hls`, `dash`,
`httpstream`, `rtmp(s)`, `rtsp(s)`, `srt`). Đường dẫn trên máy, `file://` và đường dẫn chia
sẻ mạng kiểu `//máy/share` bị từ chối: trên Windows, chỉ cần mở đường dẫn kiểu đó là máy có
thể gửi hash mật khẩu sang máy lạ.

Một tuỳ chọn cần biết: `mpv://...?app=<base64>` cho phép trang web chỉ định
chương trình để mở link. Tính năng này **mặc định tắt**; muốn dùng phải liệt kê
cụ thể trong `allowed_apps` ở
[`script-opts/protocol_hook.conf`](script-opts/protocol_hook.conf).

## Dùng với Handlers Helper (Firefox)

[Handlers Helper](https://github.com/KenShinNguyen/FirefoxTweaksVN/blob/main/userscript/Handlers%20Helper.md)
là userscript gửi link sang `protocol_hook` bằng kéo thả. Có bản riêng cho macOS (gom link bằng
⌥ Option + click). Nó có thể gửi cả một batch nhiều link trong một lần, nối bằng dấu cách;
`protocol_hook` kiểm tra **từng** link, và một phần tử không phải URL làm hỏng cả batch.

Với `ytdl` và `ytdla`, `quit_after_ytdl=managed` là mặc định ở đây. mpv báo tiến độ
và tự thoát sau khi tải xong nếu chỉ mở để tải. Đóng mpv sớm sẽ hủy tác vụ.
Đặt `quit_after_ytdl=yes` trong `script-opts/protocol_hook.conf` để giao cả nhóm link cho
yt-dlp chạy nền rồi thoát như bộ gọn FirefoxTweaksVN. Giá trị `no` cũng chạy nền
nhưng không gửi lệnh thoát. Chỉ cài một bản `protocol_hook.lua`.

`ytdl` và `ytdla` chuyển `referer=` cho yt-dlp, nên tải được từ máy chủ kiểm tra Referer.
`title=<base64>` đặt tên tệp là `<tiêu đề> [<id>]`; ký tự tạo thư mục hoặc thuộc cú pháp
mẫu tên của yt-dlp bị đổi thành `_`. Nút tải của userscript MPV-M3U8 dùng cả hai.

Khi chuyển từ FirefoxTweaksVN cũ, thoát mpv và chuyển thư mục `scripts/ytproxy` ra ngoài
`scripts` nếu có. Giữ lại `scripts/http-ytproxy` của bản mới.

Trên macOS, link `mpv://` đi vào mpv.app, nên phải đưa app vào Applications và mở một lần:

```sh
ln -sfn "$(brew --prefix)/opt/mpv/mpv.app" /Applications/mpv.app
open -a mpv
```

`http-ytproxy` chỉ tham gia khi mpv tự phát link YouTube (action `play`/`mpvy`, hướng `mpv`/`pipe`
của userscript). `stream` và `ytdl` chạy streamlink/yt-dlp riêng nên không qua proxy, còn
`proxy=` trong `protocol_hook.conf` hoặc action `mpv69`/`ls69` đặt proxy khác nên
`http-ytproxy` tự đứng ngoài.

## Giấy phép

Phần tự viết của repo dùng giấy phép [MIT](LICENSE). Script, shader và phông chữ đi kèm giữ giấy
phép riêng, liệt kê trong [THIRD_PARTY.md](THIRD_PARTY.md).

## Scripts and Shaders Credits

- [mpv-player/autocrop](https://github.com/mpv-player/mpv/blob/master/TOOLS/lua/autocrop.lua)
- [ObserverOfTime/clipshot](https://github.com/ObserverOfTime/mpv-scripts/blob/master/clipshot.lua)
- [po5/evafast](https://github.com/po5/evafast)
- [po5/memo](https://github.com/po5/memo)
- [voz.vn/protocol_hook](https://github.com/FirefoxUniverse/FirefoxTweaksVN/tree/main/mpv)
- [natural-harmonia-gropius/quality-menu](https://github.com/natural-harmonia-gropius/mpv-quality-menu)
- [4e6/mpv-reload](https://github.com/4e6/mpv-reload)
- [snylonue/slicing_copy](https://github.com/snylonue/mpv_slicing_copy) (Modified)
- [jouni/mpv_sponsorblock_minimal](https://codeberg.org/jouni/mpv_sponsorblock_minimal)
- [Sagnac/streamsave](https://github.com/Sagnac/streamsave)
- [po5/thumbfast](https://github.com/po5/thumbfast)
- [tomasklaen/uosc](https://github.com/tomasklaen/uosc)
- [serenae-fansubs/webm](https://github.com/serenae-fansubs/mpv-webm)
- [Idlusen/mpv-ytsub](https://github.com/Idlusen/mpv-ytsub)

---

- [bjin/mpv-prescalers](https://github.com/bjin/mpv-prescalers/tree/master/gather)
    - RAVU
    - NNEDI
- [igv/gist](https://gist.github.com/igv)
    - KrigBilateral.glsl
- [Artoriuz/glsl-chroma-from-luma-prediction](https://github.com/Artoriuz/glsl-chroma-from-luma-prediction)
    - CfL_Prediction.glsl
- [Artoriuz/ArtCNN](https://github.com/Artoriuz/ArtCNN)
    - ArtCNN (Compute Version)
- [an3223/shaders](https://github.com/AN3223/dotfiles/tree/master/.config/mpv/shaders)
    - nlmeans.glsl
    - hdeband.glsl
- [haasn/libplacebo.org](https://libplacebo.org/custom-shaders/#full-example)
    - filmgrain.glsl

### Khi YouTube giới hạn phụ đề

Khi FFmpeg hoặc libcurl (mpv 0.42 trở lên) báo HTTP 429 ngay trước lỗi mở phụ đề YouTube, mpv bỏ qua bản dịch trùng và thử phụ đề không dịch theo thứ tự ngôn ngữ đã đặt. Nếu bản gốc cũng lỗi, script ngừng chuyển qua các bản trực tuyến khác. Trong 120 giây tiếp theo của phiên mpv, khi mở lại YouTube với cấu hình mặc định, mpv chỉ yêu cầu vi-orig, en-orig và en. Alt+y vẫn có thể nạp bản VTT đã lưu. Hết thời gian chờ, mở lại video để thử bản dịch. YouTube có thể giới hạn lâu hơn.
