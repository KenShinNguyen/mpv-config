#!/bin/bash
# macOS / Apple Silicon, Bash 3.2+
set -euo pipefail
umask 077
stop() { printf '\nDừng: %s\n' "$*" >&2; exit 1; }
sha256() { shasum -a 256 | cut -c 1-64; }
# versions.txt băm tệp văn bản sau khi bỏ CR, nên bản CRLF cũng khớp.
released() {
    grep -Fxq "$(sha256 < "$1")  $2" versions.txt ||
        grep -Fxq "$(LC_ALL=C tr -d '\r' < "$1" | sha256)  $2" versions.txt
}
cd "$(dirname "$0")"
pkg=$(pwd -P)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || stop "Cần macOS Apple Silicon. Hãy dùng Terminal chạy native ARM64."
[[ $EUID != 0 ]] || stop "Hãy chạy bằng tài khoản thường, không dùng sudo."
export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
brew=/opt/homebrew/bin/brew
[[ -x "$brew" ]] || stop "Không thấy Homebrew ARM64 tại /opt/homebrew/bin/brew. Kiểm tra bằng brew --prefix."
cfg="${MPV_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/mpv}"
case "$cfg" in
    /*) ;;
    *) stop "MPV_HOME phải là đường dẫn tuyệt đối. Giá trị hiện tại: $cfg" ;;
esac
if [[ -n ${MPV_HOME:-} ]]; then
    printf 'MPV_HOME: %s\n' "$cfg"
    [[ -d "$cfg" && -f "$cfg/mpv.conf" ]] || stop "Không tìm thấy mpv.conf trong MPV_HOME. Chưa thay đổi gì."
fi
if [[ -d "$cfg" ]]; then
    cfg=$(cd -P "$cfg" && pwd -P)
elif [[ -e "$cfg" || -L "$cfg" ]]; then
    stop "Đường dẫn cấu hình không hợp lệ."
fi
home_real=$(cd -P "$HOME" && pwd -P)
[[ "$cfg" != / && "$cfg" != "$home_real" && "$cfg" != "$home_real/.config" && "$cfg" != "$home_real/Documents" && "$cfg" != "$home_real/Downloads" ]] || stop "Cần thư mục riêng cho mpv."
[[ "$cfg" == "$home_real/"* || "$cfg" == /Volumes/*/* ]] || stop "Hãy kiểm tra thư mục cấu hình: $cfg"
[[ "$pkg/" != "$cfg/"* && "$cfg/" != "$pkg/"* ]] || stop "Giải nén gói cập nhật bên ngoài thư mục cấu hình."
if pgrep -xi mpv >/dev/null; then stop "Hãy thoát mpv bằng Command + Q."; fi
shasum -a 256 -c SHA256.txt > /dev/null || stop "Gói bị thiếu hoặc sai dữ liệu."
formulae=$("$brew" list --formula --full-name)
casks=$("$brew" list --cask --full-name)
found=0
for name in $formulae; do
    case "${name##*/}" in
        mpv|mpv-full|mpv-git) kind=formula; token="$name"; found=$((found+1)) ;;
    esac
done
for name in $casks; do
    case "${name##*/}" in
        mpv|mpv-app|stolendata-mpv|mpv@*) kind=cask; token="$name"; found=$((found+1)) ;;
    esac
done
[[ $found == 1 ]] || stop "Phát hiện $found bản mpv. Hãy kiểm tra brew list --versions | grep mpv. Không cài thêm bản khác."
echo 'Bản @COMMIT@'
printf 'Homebrew: %s (%s)\nCấu hình: %s\n' "$token" "$kind" "$cfg"
echo "Cập nhật mọi tệp cấu hình đã đổi và thêm tệp còn thiếu. Hỏi trước khi ghi đè tệp bạn tự sửa."
echo 'Sao lưu cấu hình trước khi nâng cấp. Homebrew có thể cập nhật các thư viện phụ thuộc.'
printf 'Gõ Y rồi Return để tiếp tục: '
read -r answer
[[ $answer == Y || $answer == y ]] || exit 0
mkdir -p "$(dirname "$cfg")"
work=$(mktemp -d "$(dirname "$cfg")/mpv-update.XXXXXXXX")
stage="$work/new"
mkdir "$stage"
if [[ -d "$cfg" ]]; then
    cp -pRP "$cfg/." "$stage/"
fi
added=0 updated=0 kept=0
while IFS= read -r f <&3; do
    dest="$stage/$f"
    part="$dest"
    while [[ "$part" != "$stage" ]]; do
        [[ ! -L "$part" ]] || stop "Có liên kết tại $f. Cấu hình cũ giữ nguyên."
        part=${part%/*}
    done
    if [[ -e "$dest" ]]; then
        [[ -f "$dest" ]] || stop "Đường dẫn bị trùng: $f"
        if cmp -s "config/$f" "$dest"; then continue; fi
        if ! released "$dest" "$f"; then
            printf 'Bạn đã sửa %s. Ghi đè bằng bản mới? [y/N] ' "$f"
            read -r answer || answer=
            if [[ $answer != Y && $answer != y ]]; then
                echo "  Giữ bản của bạn. Bản mới: $pkg/config/$f"
                kept=$((kept+1))
                continue
            fi
        fi
        updated=$((updated+1))
    else
        added=$((added+1))
    fi
    mkdir -p "$(dirname "$dest")"
    cp -p "config/$f" "$dest"
done 3< files.txt
# local.conf là của người dùng: chỉ tạo khi chưa có.
if [[ ! -e "$stage/local.conf" && ! -L "$stage/local.conf" ]]; then
    cp config/local.conf.example "$stage/local.conf"
fi
echo "Cấu hình: $added tệp mới, $updated tệp cập nhật, $kept tệp giữ nguyên theo ý bạn."
chmod u+x "$stage/scripts/uosc/bin/ziggy-darwin"
echo "Đang cập nhật $token..."
"$brew" upgrade "--$kind" "$token" || stop "Homebrew chưa cập nhật thành công. Chưa thay cấu hình."
if [[ $kind == formula ]]; then
    player="$("$brew" --prefix "$token")/bin/mpv"
else
    player="/Applications/mpv.app/Contents/MacOS/mpv"
    if [[ ! -x "$player" ]]; then player="$HOME/Applications/mpv.app/Contents/MacOS/mpv"; fi
fi
[[ -x "$player" ]] || stop "Không tìm thấy mpv sau khi nâng cấp. Cấu hình cũ giữ nguyên."
version=$("$player" --no-config --version)
printf '%s\n' "$version" | head -n 1
if [[ $version =~ ^mpv[[:space:]]+v?0\.([0-9]+) ]]; then
    (( BASH_REMATCH[1] >= 40 )) || stop "Cần mpv 0.40 trở lên."
fi
MPV_HOME="$stage" "$player" --config-dir="$stage" --load-scripts=no --vo=null --ao=null --keep-open=no --frames=1 av://lavfi:testsrc > "$work/check.log" 2>&1 || stop "Không mở được video thử. Xem $work/check.log"
if grep -Ei 'Error parsing option|Error parsing config file|Error setting option' "$work/check.log"; then
    stop "Có lỗi cấu hình. Xem $work/check.log"
fi
if pgrep -xi mpv >/dev/null; then stop "mpv đang mở. Cấu hình cũ giữ nguyên."; fi
if [[ -d "$cfg" ]]; then
    mv "$cfg" "$work/backup"
    echo "Bản sao cấu hình cũ: $work/backup"
fi
if ! mv "$stage" "$cfg"; then
    if [[ -d "$work/backup" && ! -e "$cfg" ]]; then mv "$work/backup" "$cfg"; fi
    stop "Chưa cài được cấu hình. Kiểm tra $work"
fi
echo "UPDATE OK — Mở video, nhấp chuột phải → Video → Presets → Auto."
if ! file "$cfg/scripts/uosc/bin/ziggy-darwin" | grep -q arm64; then
    echo "Tiện ích ziggy của uosc là bản Intel. Một số chức năng có thể cần Rosetta 2."
fi
