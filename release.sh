#!/bin/bash
# Package only the signed application and the verified example folder.
set -euo pipefail
cd "$(dirname "$0")"
# Never bundle local notes, shortcuts, or hidden files from the sample folder.
[[ $(find Examples/Classical -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ') == 2 ]]
[[ ! -L Examples/Classical && -f Examples/Classical/练习数据.keytrace && -d Examples/Classical/录音 ]]
if [[ -n "$(find Examples/Classical -type l -print -quit)" ]]; then exit 1; fi
./sample.sh --verify
./build.sh --universal
mkdir -p dist
work="$(mktemp -d "$PWD/.build/package.XXXXXX")"
app=".build/release/KeyTrace.app"
mkdir -p "$work/bundle/Examples" "$work/verify" "$work/standalone"
ditto --noextattr --noqtn "$app" "$work/bundle/KeyTrace.app"
ditto --noextattr --noqtn Examples/Classical "$work/bundle/Examples/Classical"
cat > "$work/bundle/Start Here - 使用说明.txt" <<'EOF'
KeyTrace · macOS 15+
Move KeyTrace.app to Applications and copy Examples/Classical to a writable folder.
Launch KeyTrace and press Command-O to open Classical/练习数据.keytrace.
Keep the 录音 folder alongside the data file. Changes are saved to the open archive.
The globe switches between English and Simplified Chinese.
Connect a USB MIDI keyboard or press Command-B to set up Bluetooth MIDI.
Check the input menu for a green dot. Use Appearance to select System, Light or Dark.

将 KeyTrace.app 放入「应用程序」，将 Examples/Classical 整个文件夹复制到可写位置。
启动琴迹，按 ⌘O 打开 Classical/练习数据.keytrace。请保留同级「录音」目录。
新数据自动保存到当前存档。点击右上角地球按钮切换语言。
通过 USB 数据线连接钢琴，或按 ⌘B 配置蓝牙 MIDI。确认输入菜单的绿色圆点后即可练习。
在「外观」菜单选择跟随系统、白天或黑夜。

https://github.com/Wubeizhongxinghua/KeyTrace
EOF
ditto -c -k --norsrc --noextattr --noqtn "$work/bundle" "$work/KeyTrace-macOS-universal.zip"
ditto -c -k --norsrc --noextattr --noqtn --keepParent "$work/bundle/Examples/Classical" "$work/KeyTrace-Classical.zip"
ditto -x -k "$work/KeyTrace-macOS-universal.zip" "$work/verify"
ditto -x -k "$work/KeyTrace-Classical.zip" "$work/standalone"
codesign --verify --deep --strict --verbose=2 "$work/verify/KeyTrace.app"
xcrun lipo "$work/verify/KeyTrace.app/Contents/MacOS/KeyTrace" -verify_arch arm64 x86_64
diff -qr Examples/Classical "$work/verify/Examples/Classical"
diff -qr Examples/Classical "$work/standalone/Classical"
if find "$work/verify" "$work/standalone" \( -name '.DS_Store' -o -name '*.keytrace-*' -o -name '._*' \) | grep -q .; then
    echo "Unexpected metadata in release" >&2
    exit 1
fi
cp "$work"/KeyTrace-*.zip dist/
(cd dist && shasum -a 256 KeyTrace-macOS-universal.zip KeyTrace-Classical.zip > SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)
echo "Verified release in dist/"
