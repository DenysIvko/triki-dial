#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.0
app=".build/Triki Dial.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Tray/*.ico "$app/Contents/Resources/"
if [[ ${POSTHOG_PROJECT_KEY:-} == phc_* ]]; then
    printf "%s" "$POSTHOG_PROJECT_KEY" > "$app/Contents/Resources/posthog-project-token.txt"
else
    rm -f "$app/Contents/Resources/posthog-project-token.txt"
fi
if [[ ! -e "$app/Contents/Resources/Triki.icns" || Tools/Icon.swift -nt "$app/Contents/Resources/Triki.icns" ]]; then
    swift Tools/Icon.swift
    iconutil -c icns .build/Triki.iconset -o "$app/Contents/Resources/Triki.icns"
fi
swiftc -O -swift-version 5 Sources/*.swift -o "$app/Contents/MacOS/TrikiDial"
cp Info.plist "$app/Contents/"
version=$(cat VERSION)
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [[ ${1:-} == install ]]; then
    target="$HOME/Applications/Triki Dial.app"
    if [[ -d "$target" && "$(defaults read "$target/Contents/Info.plist" CFBundleIdentifier)" != local.triki.dial ]]; then
        echo "Another app already exists at $target" >&2
        exit 1
    fi
    ditto "$app" "$target"
    codesign --verify --strict "$target"
    echo "Installed $target"
fi
