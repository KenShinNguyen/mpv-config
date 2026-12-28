#!/bin/sh
# From the root of mpv-config. No browser, YouTube or hardware decoder needed.
set -eu
for preset in balanced battery quality 4k live; do
    out=$(mpv --config-dir="$PWD" --profile="m1-$preset" --load-scripts=no --no-ytdl \
        --script="$PWD/scripts/youtube-auto-audio.lua" --script="$PWD/tests/m1_smoke.lua" \
        --vo=null --ao=null --keep-open=no --frames=1 av://lavfi:testsrc 2>&1)
    echo "$out" | grep -q 'M1 selector OK' || { echo "$out"; exit 1; }
    echo "m1-$preset OK"
done
