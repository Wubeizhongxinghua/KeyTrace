#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
folder="$root/Examples/Classical"
case "$#:${1:-}" in
    0:) mode=--output; if [[ -e "$folder" ]]; then mode=--verify; fi ;;
    1:--verify) mode=--verify ;;
    2:--verify|2:--output) mode=$1; folder=$2 ;;
    *) echo "Usage: ./sample.sh [--verify [folder] | --output new-folder]" >&2; exit 2 ;;
esac
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -sdk "$(xcrun --show-sdk-path)" -target "$(uname -m)-apple-macosx15.0" \
    -swift-version 5 -warnings-as-errors \
    "$root"/Sources/{Models,Ledger,Archive,Tempo,Media,Transport,Sound,Bounce}.swift \
    "$root"/Tools/Sample{Music,Archive}.swift -o "$work/sample"
"$work/sample" "$mode" "$folder"
