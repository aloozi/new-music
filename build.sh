#!/bin/bash
set -eu
cd "$(dirname "$0")"
stage=$(mktemp -d)
app="$stage/潮汐音乐.app"
mkdir -p outputs
mkdir -p "$app/Contents/"{MacOS,Resources} work
swiftc -swift-version 5 -module-cache-path work/cache Sources/*.swift -o "$app/Contents/MacOS/Tide"
cp Info.plist "$app/Contents/"
swift -module-cache-path work/cache Artwork.swift "$app/Contents/Resources"
codesign --force --sign - "$app"
ditto -c -k --keepParent "$app" "outputs/Tide-$(uname -m).zip"
codesign --verify --strict "$app"
"$app/Contents/MacOS/Tide" --test
ditto "$app" outputs/潮汐音乐.app
rm -rf "$stage"
