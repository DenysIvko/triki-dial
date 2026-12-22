#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "${1:-}" != universal ]]; then ./build.sh; fi
name="Triki Dial Lab.app"
app=".build/$name"
ditto ".build/Triki Dial.app" "$app"
for key in CFBundleName CFBundleDisplayName; do
    plutil -replace "$key" -string "Triki Dial Lab" "$app/Contents/Info.plist"
done
plutil -replace CFBundleIdentifier -string local.triki.dial.lab "$app/Contents/Info.plist"
if [[ "${1:-}" == universal ]]; then
    lipo -create .build/TrikiDial-{arm64,x86_64} -output "$app/Contents/MacOS/TrikiDial"
    lipo "$app/Contents/MacOS/TrikiDial" -verify_arch arm64 x86_64
fi
codesign --force --sign - "$app"
codesign --verify --strict "$app"
mkdir -p dist
ditto -c -k --keepParent --norsrc --noextattr "$app" dist/Triki-Dial-Lab-macOS.zip
if [[ "${1:-}" == install ]]; then
    target="$HOME/Applications/$name"
    if [[ -d "$target" && "$(defaults read "$target/Contents/Info.plist" CFBundleIdentifier)" != local.triki.dial.lab ]]; then
        echo "Another app already exists at $target" >&2
        exit 1
    fi
    ditto "$app" "$target"
    codesign --verify --strict "$target"
    echo "Installed $target"
fi
