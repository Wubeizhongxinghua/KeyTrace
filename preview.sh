#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build Preview
sources=()
for f in Sources/*.swift; do
    if [[ $f != Sources/KeyTraceApp.swift ]]; then sources+=("$f"); fi
done
xcrun swiftc -sdk "$(xcrun --show-sdk-path)" -swift-version 5 -target "$(uname -m)-apple-macosx15.0" "${sources[@]}" Tools/Preview.swift -o .build/Preview
.build/Preview "$@"
.build/Preview --en "$@"
