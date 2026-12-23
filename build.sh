#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="${1:-$PWD/build}"
app="$out/Codex 余量.app"
mkdir -p "$out"
if [ -e "$app" ]; then
    echo "目标位置已有同名应用。请用另一个空目录构建。" >&2
    exit 1
fi
stage="$(mktemp -d "${TMPDIR:-/tmp}/QuotaBar.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
bundle="$stage/Codex 余量.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$stage/QuotaBar.iconset"
xcrun swift Tools/Icon.swift "$stage/QuotaBar.iconset"
/usr/bin/iconutil --convert icns "$stage/QuotaBar.iconset" --output "$bundle/Contents/Resources/QuotaBar.icns"
cp Info.plist "$bundle/Contents/Info.plist"
plutil -lint "$bundle/Contents/Info.plist"
xcrun swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" ./*.swift -o "$bundle/Contents/MacOS/QuotaBar"
/usr/bin/codesign --force -s - --timestamp=none "$bundle"
/usr/bin/codesign --verify --strict --verbose=2 "$bundle"
/usr/bin/ditto "$bundle" "$app"
/usr/bin/codesign --verify --strict "$app"
echo "$app"
