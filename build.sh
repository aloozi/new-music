#!/bin/bash
set -eu
cd "$(dirname "$0")"
stage=$(mktemp -d)
app="$stage/潮汐音乐.app"
mkdir -p outputs
mkdir -p "$app/Contents/"{MacOS,Resources} work
swiftc -swift-version 5 -module-cache-path work/cache Sources/*.swift -o "$app/Contents/MacOS/Tide"
cp Info.plist "$app/Contents/"
[ -f Service/node_modules/node-bin-darwin-arm64/bin/node ] || (cd Service && npm ci --ignore-scripts --no-audit --no-fund)
mkdir -p "$app/Contents/Helpers" "$app/Contents/Resources/Service"
cp Service/node_modules/node-bin-darwin-arm64/bin/node "$app/Contents/Helpers/node"
cp Service/node_modules/node-bin-darwin-arm64/LICENSE "$app/Contents/Resources/Service/Node-LICENSE"
cp Service/bridge.cjs Service/package*.json "$app/Contents/Resources/Service/"
rsync -a --exclude=node-bin-darwin-arm64 --exclude=.bin --exclude=.DS_Store Service/node_modules "$app/Contents/Resources/Service/"
codesign --force --sign - "$app/Contents/Helpers/node"
echo '{"id":"check","route":"health"}' | "$app/Contents/Helpers/node" "$app/Contents/Resources/Service/bridge.cjs" | grep '4.42.1'
swift -module-cache-path work/cache Artwork.swift "$app/Contents/Resources"
codesign --force --sign - "$app"
ditto -c -k --keepParent "$app" "outputs/Tide-$(uname -m).zip"
codesign --verify --strict "$app"
"$app/Contents/MacOS/Tide" --test
ditto "$app" outputs/潮汐音乐.app
rm -rf "$stage"
