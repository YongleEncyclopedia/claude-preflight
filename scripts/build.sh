#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="build/Claude 连接自检.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/Preflight.iconset
xcrun swift scripts/icon.swift build/Preflight.iconset
iconutil -c icns build/Preflight.iconset -o "$app/Contents/Resources/Preflight.icns"
cp Info.plist "$app/Contents/Info.plist"
arch="$(uname -m)"
xcrun swiftc -O -swift-version 5 -target "${arch}-apple-macos15.0" Sources/*.swift -o "$app/Contents/MacOS/ClaudePreflight"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
echo "$app"
