#!/bin/bash
# Build animated README examples from native views in an isolated process.
set -euo pipefail
cd "$(dirname "$0")"
command -v ffmpeg >/dev/null
command -v ffprobe >/dev/null
mkdir -p .build Docs/{en,zh}
files=()
for f in Sources/*.swift; do
    [[ $f == Sources/KeyTraceApp.swift ]] || files+=("$f")
done
xcrun swiftc -sdk "$(xcrun --show-sdk-path)" -swift-version 5 -target "$(uname -m)-apple-macosx15.0" "${files[@]}" Tools/Demo.swift -o .build/Demo
for locale in en zh; do
    work=$(mktemp -d "$PWD/.build/demo-$locale.XXXXXX")
    .build/Demo "$locale" "$work" "$@"
    for list in "$work"/*.ffconcat; do
        title=$(basename "$list" .ffconcat)
        gif="Docs/$locale/$title.gif"
        ffmpeg -nostdin -v error -f concat -safe 0 -i "$list" -filter_complex \
          "scale=964:-2:flags=lanczos,split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle" \
          -fps_mode vfr -loop 0 -final_delay 100 -y "$gif"
        frames=$(ffprobe -v error -select_streams v:0 -show_entries stream=nb_frames -of csv=p=0 "$gif")
        test "$frames" -gt 1
        echo "$gif · $frames frames"
    done
    # Only remove frames created inside this run's unique temporary directory.
    find "$work" -type f \( -name '*.png' -o -name '*.ffconcat' \) -delete
    rmdir "$work"
done
