#!/bin/bash
# Regenerate the shared menu bar and notification area icons with librsvg and ImageMagick.
set -euo pipefail
cd "$(dirname "$0")/../Tray"
for name in Ready Attention; do
    rsvg-convert -w 288 "$name.svg" | magick png:- -define icon:auto-resize=48,36,32,24,20,18,16 "$name.ico"
done
