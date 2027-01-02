# Firefox + mpv

Dùng `suite.py` để chọn hồ sơ Firefox, cài hoặc cập nhật cấu hình mpv và tùy chọn thêm mpv-http-ytproxy. Mặc định, `install` và `rollback` chỉ hiện những thay đổi dự kiến. Thêm `--apply` mới ghi vào thư mục đích.

## Chuẩn bị

- Giải nén toàn bộ ZIP vào thư mục riêng rồi mở terminal tại thư mục chứa `suite.py`. Bản ZIP chạy được khi không có Git. Nếu dùng mã nguồn, đặt ba repo `FirefoxTweaksVN`, `mpv-config`, `mpv-http-ytproxy` cạnh nhau rồi vào `mpv-config`.
- Dùng Python 3.11 trở lên. Trên Windows dùng `py -3` thay cho `python3`. Linux và macOS cần có `pgrep`.
- Cài sẵn ứng dụng muốn cấu hình. Mở Firefox một lần để tạo hồ sơ. mpv cần phiên bản 0.40 trở lên và cần tìm được `yt-dlp` để phát YouTube.
- Nếu đã dùng ytproxy cũ, chuyển **cả** thư mục `scripts/ytproxy` ra ngoài `scripts` trước khi cài. Giữ nguyên `scripts/http-ytproxy` nếu đã có.

## Chọn hồ sơ và xem trước

```sh
python3 suite.py check
python3 suite.py profiles
```

`check` hiện các phiên bản nguồn, công cụ trong PATH và đường dẫn userscript thích hợp. Trong ZIP, lệnh này so sánh SHA-256 của các tệp với `manifest.json`. Chỉ dùng bản tải từ nguồn tin cậy vì manifest không có chữ ký số.

`profiles` liệt kê tên và thư mục hồ sơ tìm được. Có thể chỉ định `profiles --ini "/đường/dẫn/profiles.ini"`. Nếu danh sách trống, mở `about:profiles` trong Firefox và lấy **Thư mục gốc** của hồ sơ có `prefs.js`.

| Preset | Thay đổi chính |
| --- | --- |
| `balanced` | Cho phép mở mpv:// bằng ứng dụng ngoài, sắp xếp Ctrl+Tab theo lần dùng gần nhất và khôi phục tab ghim theo nhu cầu. |
| `performance` | Thêm giải mã video bằng phần cứng và đặt bộ nhớ đệm RAM của trình duyệt ở 128 MiB. |
| `privacy` | Bật Global Privacy Control và container, tắt gợi ý tìm kiếm, một số cơ chế tải trước và gửi báo cáo sức khỏe. |
| `low-memory` | Đặt bộ nhớ đệm RAM ở 32 MiB, giảm đệm media và cho phép giải phóng tab khi thiếu RAM. |

Cả bốn preset đều có ba tùy chọn của `balanced`. Đây là các giá trị cấu hình, hiệu quả phụ thuộc vào phiên bản Firefox và phần cứng. Mỗi preset có bản `user.js` để xem trong `presets/` của ZIP.

### Linux và macOS

Thay giá trị `FF` bằng đường dẫn vừa tìm được. Nếu mpv dùng thư mục riêng, sửa `CFG` cho khớp.

```sh
FF="/đường/dẫn/đến/hồ sơ Firefox"
CFG="${MPV_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/mpv}"
python3 suite.py install --firefox-profile "$FF" --preset balanced --config-dir "$CFG"
```

Thoát hẳn Firefox và mpv, đọc danh sách thay đổi rồi chạy lại với `--apply`.

```sh
python3 suite.py install --firefox-profile "$FF" --preset balanced --config-dir "$CFG" --apply
python3 suite.py status --firefox-profile "$FF" --config-dir "$CFG"
```

### Windows PowerShell

Nếu mpv chạy ở chế độ portable, dùng thư mục `portable_config` cạnh `mpv.exe` làm `$cfg`. Thay đường dẫn hồ sơ và `mpv.com` cho đúng máy.

```powershell
$ff = "C:\Users\Ten\AppData\Roaming\Mozilla\Firefox\Profiles\ten.default-release"
$cfg = Join-Path $env:APPDATA "mpv"
$player = "D:\mpv\mpv.com"
py -3 suite.py install --firefox-profile "$ff" --preset balanced --config-dir "$cfg" --mpv "$player"
py -3 suite.py install --firefox-profile "$ff" --preset balanced --config-dir "$cfg" --mpv "$player" --apply
```

### Cài riêng từng phần

- Để chỉ cài Firefox hoặc đổi preset, dùng `python3 suite.py install --firefox-profile "$FF" --preset privacy`. Chạy lại với `--apply` rồi mở Firefox để nạp giá trị mới.
- Để chỉ cài mpv, dùng `python3 suite.py install --config-dir "$CFG"`. Trên máy có nhiều bản mpv, chỉ định `--mpv` với đường dẫn tới bản muốn kiểm tra.
- Để thêm proxy, thêm `--with-proxy` vào lệnh cài mpv. Khi áp dụng, Cargo biên dịch từ mã nguồn với `--locked`. Lần đầu cần mạng để tải thư viện, Rust và trình liên kết phù hợp, trên Windows thường là Visual Studio C++ Build Tools. Bản xem trước chưa đếm tệp thực thi này. Proxy tạo chứng chỉ và khóa riêng tại máy khi cần. Bỏ cờ này trong lần cập nhật tiếp theo vẫn giữ proxy đã cài.

## Kết nối Firefox với mpv

1. Dùng Tampermonkey hoặc Violentmonkey để nhập **một** tệp do `suite.py check` chỉ ra. Chọn `Handlers Helper macOS.user.js` trên macOS, `Handlers Helper.user.js` trên Windows và Linux. Userscript có thể tự cập nhật từ nhánh main.
2. Kéo một liên kết video sang phải. Khi Firefox hỏi ứng dụng cho `mpv://`, chọn mpv. Trên Windows chọn `mpv.exe`, trên Linux chọn tệp thực thi từ `command -v mpv`. Trên macOS mở mpv.app từ Applications một lần để đăng ký ứng dụng.
3. Kiểm tra video mở được. Để đổi ứng dụng, vào `about:preferences` → Ứng dụng. Xem hướng dẫn thao tác trong [Handlers Helper](https://github.com/KenShinNguyen/FirefoxTweaksVN/blob/main/userscript/Handlers%20Helper.md).

Việc cài tiện ích và cấp quyền mở liên kết do bạn thực hiện trong Firefox. Bộ cài giữ nguyên liên kết giao thức hệ thống, quyền của trình duyệt và kho chứng chỉ hệ điều hành.

## Sao lưu và hoàn tác

```sh
python3 suite.py status --firefox-profile "$FF" --config-dir "$CFG"
python3 suite.py rollback --firefox-profile "$FF" --config-dir "$CFG"
python3 suite.py rollback --firefox-profile "$FF" --config-dir "$CFG" --apply
```

- Mỗi thư mục đích có một thư mục sao lưu bên cạnh, ví dụ `.mpv.updates`. Giữ riêng các bản sao lưu vì chúng có thể chứa cấu hình cá nhân. Mỗi lần hoàn tác lùi một phiên bản. Khi hai mã cài đặt khác nhau, chọn riêng từng thành phần. Ví dụ sau khi chỉ đổi preset, dùng `python3 suite.py rollback --firefox-profile "$FF" --apply`.
- Firefox giữ các dòng `user_pref` có sẵn trong `user.js`, kể cả khi trùng với preset. Công cụ hỗ trợ tệp UTF-8 với một lệnh trên mỗi dòng. Nếu gặp cú pháp lạ hoặc phát hiện chỉnh sửa sau khi cài, công cụ dừng để bạn lưu phần thay đổi riêng. Khi đổi hoặc gỡ preset, chỉ các khóa đã quản lý trong `prefs.js` được xét khôi phục. Giá trị khác với giá trị đã áp dụng được giữ nguyên. Khóa bị Firefox bỏ đi khi trùng mặc định có thể được tạo lại từ bản ghi trước đó.
- Với mpv, công cụ cập nhật các tệp bạn chưa sửa so với những bản đã phát hành, kể cả `mpv.conf`. `mpv.conf` và `script-opts/protocol_hook.conf` bạn đã sửa được giữ. Nếu `mpv.conf` đó chưa nạp `local.conf`, công cụ in ra dòng cần thêm. Chỉ dùng `--replace` sau khi xem các xung đột được báo. Cờ này chỉ áp dụng cho mpv.
- Nếu tiến trình bị ngắt, xem `status` rồi chạy `rollback` riêng cho thành phần báo gián đoạn. Sao lưu áp dụng cho các tệp mà bộ cài quản lý. Hãy sao lưu toàn bộ hồ sơ riêng nếu cần giữ cả lịch sử, mật khẩu và tiện ích.

## Tạo lại ZIP từ mã nguồn

Trong repo mpv-config với hai repo còn lại bên cạnh, chạy các lệnh sau. Chọn tên ZIP chưa tồn tại.

```sh
python3 tests/test_suite.py -v
python3 tools/update/build_suite.py Firefox-mpv.zip
```

Gói tạo theo cách này ghi phiên bản `dev`. Đặt biến môi trường `SUITE_VERSION` nếu cần số khác.

## Phát hành bản mới

Đẩy một tag `v*` nằm trên `master`. Số phiên bản lấy từ tag, không cần sửa tệp nào.

```sh
git switch master && git pull
git tag v2.2
git push origin v2.2
```

GitHub Actions kiểm thử, đóng gói với nhánh `main` mới nhất của hai repo còn lại, rồi đăng ZIP và tệp `.sha256` lên trang Releases. Nếu `protocol_hook.lua` chưa đồng bộ hoặc kiểm thử lỗi, sẽ không có gì được đăng. Tag có dấu gạch ngang như `v2.2-rc1` được đánh dấu là bản thử nghiệm.

- Muốn tự viết ghi chú, thêm `docs/releases/v2.2.md` trước khi tạo tag. Nếu không có, GitHub tự liệt kê các PR đã gộp.
- Nếu bản phát hành đã có sẵn, workflow thêm tệp còn thiếu và chỉ điền mô tả khi mô tả đang trống. ZIP đã đăng không bị ghi đè.
- Để bổ sung ZIP cho tag cũ, mở **Actions → release → Run workflow** và nhập tag. Áp dụng cho v2.1 trở đi.
