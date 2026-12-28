#!/bin/sh
# Run from the repository root, mpv 0.40+.
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for lang in en vi; do
    printf '1\n00:00:00,000 --> 00:00:05,000\n%s\n' "$lang" > "$tmp/$lang.srt"
done
export MPV_TEST_SUBS="$tmp" XDG_CACHE_HOME="$tmp/cache"
mpv --config-dir="$PWD" --input-conf="$PWD/input.conf" --load-scripts=no --no-ytdl \
    --script="$PWD/scripts/ytsub.lua" --script="$PWD/scripts/playback-dashboard.lua" \
    --script="$PWD/scripts/auto-quality.lua" --script="$PWD/tests/experience_smoke.lua" \
    --vo=null --ao=null --no-keep-open --no-resume-playback --frames=90 --quiet \
    av://lavfi:testsrc >"$tmp/out" 2>&1 || { cat "$tmp/out"; exit 1; }
if grep -Eiq 'Lua error|stack traceback|Error parsing|Error setting' "$tmp/out" ||
   ! grep -q 'Playback smoke OK' "$tmp/out"; then
    cat "$tmp/out"
    exit 1
fi
echo 'Playback smoke OK'
