#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="$PWD/琴迹.app"
if [[ "${1:-}" == "--universal" ]]; then app="$PWD/.build/release/KeyTrace.app"; fi
bundle="$app/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Resources" .build/AppIcon.iconset
swiftc=(xcrun swiftc -sdk "$(xcrun --show-sdk-path)" -target "$(uname -m)-apple-macosx15.0" -swift-version 5)
"${swiftc[@]}" Sources/Models.swift Sources/Theme.swift Sources/Mark.swift Tools/Icon.swift -o .build/Icon
.build/Icon .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$bundle/Resources/AppIcon.icns"
plutil -lint Info.plist
cp Info.plist "$bundle/"
for locale in en zh-Hans; do
    plutil -lint Resources/"$locale".lproj/InfoPlist.strings
    mkdir -p "$bundle/Resources/$locale.lproj"
    cp Resources/"$locale".lproj/InfoPlist.strings "$bundle/Resources/$locale.lproj/"
done
if [[ "${1:-}" == "--universal" ]]; then
    jobs=()
    for arch in arm64 x86_64; do
        xcrun swiftc -sdk "$(xcrun --show-sdk-path)" -target "$arch-apple-macosx15.0" -swift-version 5 -O -whole-module-optimization Sources/*.swift -o ".build/KeyTrace-$arch" &
        jobs+=("$!")
    done
    for job in "${jobs[@]}"; do wait "$job"; done
    xcrun lipo -create .build/KeyTrace-{arm64,x86_64} -output "$bundle/MacOS/KeyTrace"
    xcrun lipo "$bundle/MacOS/KeyTrace" -verify_arch arm64 x86_64
else
    "${swiftc[@]}" -O -whole-module-optimization Sources/*.swift -o .build/KeyTrace
    cp .build/KeyTrace "$bundle/MacOS/"
fi
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"
echo "$app"
