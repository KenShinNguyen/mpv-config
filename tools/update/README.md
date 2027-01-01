# Cập nhật và khôi phục cấu hình mpv

Chạy lệnh từ thư mục gốc của mpv-config với Python 3.11+, Git và mpv 0.40+.
Trên Linux cần `pgrep`. Nếu mpv nằm ngoài PATH, thêm `--mpv /đường/dẫn/mpv`.
Thoát mpv trước khi áp dụng. Không cần quyền quản trị.

## Xem trước và áp dụng

Đặt ba bản clone tin cậy cạnh nhau, giữ nguyên tên `mpv-config`, `FirefoxTweaksVN`
và `mpv-http-ytproxy`. Thư mục đích phải tách biệt với ba bản nguồn.
Các lệnh sau dành cho macOS và Linux.

```sh
cfg="${MPV_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/mpv}"
python3 tools/update/manage.py check
python3 tools/update/manage.py update --config-dir "$cfg"
python3 tools/update/manage.py update --config-dir "$cfg" --apply
```

Trên PowerShell, chọn đúng thư mục cấu hình đang dùng. Với bản portable,
thay giá trị `$cfg` bằng đường dẫn tới `portable_config`.

```powershell
$cfg = Join-Path $env:APPDATA 'mpv'
py -3 tools/update/manage.py update --config-dir "$cfg"
py -3 tools/update/manage.py update --config-dir "$cfg" --apply
```

| Tùy chọn | Tác dụng |
| --- | --- |
| `--sources DIR` | Chọn thư mục cha khác chứa ba bản clone. Mã đang sửa cũng được dùng. Hậu tố `+local` đánh dấu kho có thay đổi. |
| `--latest` | Tự tải ba nhánh mặc định từ GitHub vào thư mục tạm mỗi lần chạy. Dùng sau khi cả ba nhánh có tệp tương thích v1.2. Phù hợp khi thư mục đích chính là bản clone đang dùng. |
| `--with-proxy` | Khi áp dụng, dùng Cargo để biên dịch bản release theo Cargo.lock và cài cả chương trình lẫn main.lua. Khi xem trước, số tệp chỉ tính phần Lua của proxy. |
| `--replace` | Cho phép ghi đè các tệp xung đột sau khi sao lưu. Chỉ dùng sau khi đã xem danh sách. |
| `--apply` | Thực hiện thay đổi. Nếu bỏ cờ này, thư mục cấu hình và bản sao lưu giữ nguyên. |

Ví dụ cập nhật từ GitHub khi cả ba nhánh đã có v1.2

```sh
python3 tools/update/manage.py update --latest --with-proxy --config-dir "$cfg" --apply
```

Mỗi lần chạy `--latest` lấy phiên bản mới tại thời điểm chạy. Để áp dụng đúng
phiên bản đã xem trước, dùng ba bản clone cố định. Chỉ biên dịch nguồn tin cậy.
Công cụ chạy theo yêu cầu, không cài dịch vụ nền.

## Những tệp được quản lý

- Tệp trùng một phiên bản cũ trong lịch sử git là tệp bạn chưa sửa nên được cập nhật,
  kể cả `mpv.conf`. Nguồn phải có đủ lịch sử. Với shallow clone, chạy `git fetch --unshallow`.
- Giữ `mpv.conf` và `script-opts/protocol_hook.conf` bạn đã sửa, kể cả khi dùng `--replace`.
  Nếu `mpv.conf` đó chưa nạp `local.conf`, công cụ in ra dòng cần thêm.
  Lần đầu, tệp bạn đã sửa nằm ngoài [changes.txt](changes.txt) cũng được giữ,
  ngoại trừ hai tệp chương trình proxy khi chọn `--with-proxy`.
- Thêm tệp còn thiếu. Lần sau tự cập nhật tệp đã quản lý nếu người dùng chưa sửa.
  Nếu có chỉnh sửa, công cụ dừng để bảo vệ thay đổi. Tệp đã bị loại khỏi nguồn
  được giữ trên máy. Không sao lưu hay ghi đè khóa, chứng chỉ, lịch sử xem hoặc cookie.
- Nếu còn `scripts/ytproxy/main.lua` cũ, hãy chuyển thư mục `ytproxy` ra ngoài `scripts`.
  Proxy mới tự tạo chứng chỉ ở lần chạy đầu nếu chưa có. Giữ các tệp PEM trên máy.
- Trình quản lý userscript của Firefox tiếp tục cập nhật Handlers Helper qua `@updateURL`.
  Lệnh `check` kiểm tra **mã nguồn** của cả hai bản userscript, mã băm handler,
  phiên bản giao tiếp và thứ tự hook. Công cụ không truy cập hồ sơ trình duyệt.
- Bản cài mpv, yt-dlp và Homebrew giữ nguyên. Các trình cài ZIP riêng vẫn dùng
  cơ chế sao lưu của chúng. `rollback` chỉ quản lý các lượt cài bằng `manage.py`.

## Sao lưu và khôi phục

```sh
python3 tools/update/manage.py history --config-dir "$cfg"
python3 tools/update/manage.py rollback --config-dir "$cfg"
python3 tools/update/manage.py rollback --config-dir "$cfg" --apply
```

Ví dụ với `~/.config/mpv`, dữ liệu nằm trong `~/.config/.mpv.updates/`.
Mỗi bản ghi có mã phiên bản, SHA-256 trước và sau, cùng thư mục `before/`
chứa tệp cũ. Giữ riêng thư mục này vì cấu hình cá nhân có thể chứa thông tin nhạy cảm.
Công cụ không tự xóa bản sao lưu.

Sau khi ghi, công cụ thử phát một khung hình tổng hợp bằng mpv với script tắt.
Nếu lỗi ghi hoặc kiểm tra, công cụ tự hoàn tác. Nếu tiến trình bị ngắt, chạy
`rollback --apply` với đúng `--config-dir` để tiếp tục khôi phục. Nếu đã chỉnh
một tệp sau cập nhật, hãy sao lưu chỉnh sửa đó riêng và đưa tệp về đúng bản đã cài
trước khi thử lại. Mỗi lần hoàn tác lùi một phiên bản, gỡ tệp mới và dọn các thư
mục đã tạo nếu còn trống.

## Dành cho người bảo trì

Khi thay đổi không tương thích, tăng `mpv_url` ở đây và trong
`FirefoxTweaksVN/tools/compatibility.json`, hoặc `stream_open_filename` ở đây và
trong `mpv-http-ytproxy/compatibility.json`. Đồng bộ bản Lua phân phối bằng
`tools/sync-protocol.py` tại FirefoxTweaksVN. Chạy `python3 tests/test_update.py`
và `python3 tools/update/manage.py check`. Workflow `check-config` chạy bộ test
trên ba hệ điều hành. Khi chạy thủ công, workflow còn đối chiếu nhánh đã chọn
với `main` của hai kho còn lại.
