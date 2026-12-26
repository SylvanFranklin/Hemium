#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build/icons"
mkdir -p "$out" "$out/app.iconset"
for n in 16 32 128 256 512; do
    for scale in 1 2; do
        size=$((n * scale))
        suffix=''
        if [ "$scale" = 2 ]; then suffix=@2x; fi
        sips -z "$size" "$size" assets/legacy.png \
            --out "$out/app.iconset/icon_${n}x${n}${suffix}.png" > /dev/null
    done
done
iconutil -c icns "$out/app.iconset" -o "$out/app.icns"
xcrun actool assets/AppIcon.icon --compile "$out" --platform macosx \
    --minimum-deployment-target 15.0 --target-device mac --app-icon AppIcon \
    --output-partial-info-plist "$out/Info.plist" --output-format human-readable-text
test -s "$out/Assets.car"
