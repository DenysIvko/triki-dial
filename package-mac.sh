#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/Triki Dial.app"
ditto ".build/Triki Dial.app" "$app"
for arch in arm64 x86_64; do
    swiftc -O -swift-version 5 -target "$arch-apple-macosx14.0" Sources/*.swift -o ".build/TrikiDial-$arch"
done
lipo -create .build/TrikiDial-{arm64,x86_64} -output "$app/Contents/MacOS/TrikiDial"
lipo "$app/Contents/MacOS/TrikiDial" -verify_arch arm64 x86_64
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ln -s /Applications "$stage/Applications"
mkdir -p dist
hdiutil create -quiet -ov -volname 'Triki Dial' -srcfolder "$stage" -fs HFS+ -format UDZO dist/Triki-Dial-macOS.dmg
hdiutil verify -quiet dist/Triki-Dial-macOS.dmg
