CẬP NHẬT MPV WINDOWS 10 X64 – D:\mpv

1. Đóng mpv. Giải nén toàn bộ ZIP ra một thư mục riêng, ví dụ trong Downloads.
2. Nhấp đúp Update-mpv.cmd. Không cần mở bằng quyền quản trị nếu bạn có quyền ghi D:\mpv.
3. Kiểm tra đường dẫn Player, Config và Backup. Bấm Y để cập nhật, N để hủy.
4. Chờ UPDATE OK. Mở video, nhấp chuột phải, chọn Video > Presets > Auto.
   Alt+p bật/tắt PiP. Ctrl+r tải lại. Khi stream kẹt, mpv thử kết nối lại tối đa 3 lần.
   Xem thêm README-config.md để tùy chỉnh.

Bản mpv-git x64 tiêu chuẩn của Shinchiro, v0.42.0-269-gafd386480 (10/12/2026).
https://github.com/shinchiro/mpv-winbuild-cmake/releases/tag/20261210
SHA-256 của tệp mpv-x86_64-20261210-git-afd386480c.7z gốc
f91b579ecbbf620c7dcd4de100e5a79589fb5ea224e9d2e95c78c792d5eea63a
Mã nguồn mpv và công cụ biên dịch
https://github.com/mpv-player/mpv/tree/afd386480c
https://github.com/shinchiro/mpv-winbuild-cmake
Cấu hình
https://github.com/KenShinNguyen/mpv-config/tree/feat/smart-streaming-auto-quality

Gói thay mpv.exe, mpv.com và d3dcompiler_43.dll. Giữ nguyên yt-dlp, ffmpeg và liên kết mở tệp.
Trình cập nhật dùng portable_config nếu có, tiếp đến là %APPDATA%\mpv nếu có.
Nếu cả hai đều thiếu, trình cập nhật tạo D:\mpv\portable_config.
Nếu dùng --config-dir riêng hoặc biến MPV_HOME, hãy hủy khi đường dẫn không khớp.
Nếu đã có mpv.conf, profiles.conf, scripts\uosc\main.lua và scripts\protocol_hook.lua,
chương trình ghi đè 11 tệp trong changes và thêm tệp cấu hình còn thiếu.
Trường hợp khác sẽ chép đủ nội dung config và ghi đè các tệp cùng tên.
Các tùy chỉnh bên trong tệp bị ghi đè có thể cần chép lại từ bản sao lưu.
Không xóa tệp khác. Cần đủ dung lượng cho bản sao lưu, bao gồm cả thư mục cấu hình cũ.

KHÔI PHỤC
Đóng mpv. Xem đúng thư mục backup-... được hiển thị khi cập nhật.
Chép các tệp trong backup-...\player về D:\mpv. Chỉ giữ những tệp cũ trong ba tệp kể trên.
Để khôi phục cấu hình, đổi tên thư mục Config hiện tại để giữ lại,
rồi chép thư mục backup-...\config về đúng đường dẫn Config cũ và đặt lại tên gốc.
Nếu không có bản sao config vì trước đó chưa có cấu hình, chỉ cần đổi tên thư mục mới.
Thư mục junction không được sao lưu. Kiểm tra riêng nếu có dùng junction.
