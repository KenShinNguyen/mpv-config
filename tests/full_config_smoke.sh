#!/bin/sh
# Nạp toàn bộ cấu hình và script bằng mpv thật (0.40+), không cần mạng hay màn hình.
# Lỗi nếu mpv không nhận một tùy chọn, hoặc một script hỏng khi nạp.
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/home"
cp -R . "$tmp/config"
cp local.conf.example "$tmp/config/local.conf"
export HOME="$tmp/home" XDG_CACHE_HOME="$tmp/cache" XDG_STATE_HOME="$tmp/state"
mpv --version | head -1
# mpv kiểm tra giá trị của mọi profile khi nạp, kể cả profile của hệ điều hành khác.
mpv --config-dir="$tmp/config" --vo=null --ao=null --keep-open=no --length=3 \
    --log-file="$tmp/log" av://lavfi:testsrc2=s=640x360:r=25 >/dev/null 2>&1 \
    || { tail -40 "$tmp/log"; exit 1; }
if grep -Ei 'Error parsing|setting option .* failed|Lua error|stack traceback|(Could not|Can.t|Cannot) (load|find main)|is deprecated' "$tmp/log"; then
    exit 1
fi
for script in scripts/*.lua scripts/uosc; do
    name=$(basename "$script" .lua | tr - _)
    grep -q "Loading lua script .*$(basename "$script")" "$tmp/log" \
        || { echo "Không nạp $name"; exit 1; }
done
echo 'Full config OK'
