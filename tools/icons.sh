#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build/icons"
mkdir -p "$out/generated/product_icon"

# Use Apple's own renderings of the same vector for modern and legacy macOS.
xcrun actool assets/AppIcon.icon --compile "$out" --platform macosx \
    --minimum-deployment-target 15.0 --target-device mac --app-icon AppIcon \
    --output-partial-info-plist "$out/Info.plist" --output-format human-readable-text
test -s "$out/Assets.car"
test -s "$out/AppIcon.icns"
cp "$out/AppIcon.icns" "$out/app.icns"

# Also produce the raster sizes referenced by Chromium's resource manifest.
for n in 16 24 32 48 64 128 256; do
    sips -z "$n" "$n" assets/Hemium.png \
        --out "$out/generated/product_icon/${n}x${n}.png" >/dev/null
done
