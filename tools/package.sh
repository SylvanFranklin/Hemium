#!/bin/bash
# Link the outer process to the same release framework as its Chromium helpers.
set -euo pipefail
cd "$(dirname "$0")/.."
src="$PWD/.build/upstream/helium-macos/build/src"
build="$src/out/Default"
stage="$(mktemp -d "$PWD/.build/package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Hemium.app"
destination="$PWD/.build/Hemium.app"
contents="$app/Contents"
framework="$contents/Frameworks/Hemium Framework.framework"
executable="$contents/MacOS/Hemium"

if [ "$(plutil -extract CFBundleIdentifier raw -o - "$build/Hemium.app/Contents/Info.plist")" != dev.sylvan.Hemium ]; then
    echo 'Unexpected build product. Check the identity patch.' >&2
    exit 1
fi
ditto --norsrc --noextattr "$build/Hemium.app" "$app"
test ! -L "$framework"
test -f "$framework/Hemium Framework"
test -f "$framework/Libraries/libaperitif.dylib"
test -s "$contents/Resources/Assets.car"
test -s "$contents/Resources/app.icns"
test -s "$framework/Resources/webui_code_cache.arm64.pak"
# Set the data directory explicitly for Launch Services and helper processes.
plutil -replace CrProductDirName -string Hemium "$contents/Info.plist"
# The Blood runtime and the outer executable both target macOS 15.
plutil -replace LSMinimumSystemVersion -string 15.0 "$contents/Info.plist"
# Product name substitution also changes author names in these two strings.
# Keep the product label and attribute the upstream browser to its authors.
sed -i '' -e '/^NSHumanReadableCopyright = /s/Hemium/Helium/g' \
    -e '/^CFBundleGetInfoString = /s/Hemium/Helium/2' \
    "$contents"/Resources/*.lproj/InfoPlist.strings
credits="$contents/Resources/Hemium"
mkdir -p "$credits/assets"
cp LICENSE "$credits/"
cp assets/NOTICE "$credits/assets/"
cp "$src/LICENSE" "$credits/LICENSE.chromium"
cp "$PWD/.build/upstream/helium-macos/LICENSE.ungoogled_chromium" "$credits/"
cp .build/libHemium.dylib "$contents/Frameworks/"
rm "$executable"
xcrun clang -std=c11 -fobjc-arc -O2 -Wall -Wextra -Werror -arch arm64 \
    -mmacosx-version-min=15.0 -I.build native/main.m \
    "$framework/Libraries/libaperitif.dylib" "$framework/Hemium Framework" \
    "$contents/Frameworks/libHemium.dylib" -Wl,-rpath,@executable_path/../Frameworks \
    -framework Foundation -o "$executable"

# Local ad-hoc signing, inside out. The renderer and GPU retain Chromium's
# entitlements for JIT compilation. Only sign the isolated staging copy.
sign_local() {
    codesign --force --sign - --timestamp=none "$@"
}
sign_local "$contents/Frameworks/libHemium.dylib"
for file in "$framework"/Libraries/*.dylib "$framework"/Helpers/*; do
    if [[ "$file" == *.app ]]; then
        case "$file" in
            *Renderer.app|*Renderer\).app) kind=helper-renderer ;;
            *GPU.app|*GPU\).app) kind=helper-gpu ;;
            *) kind=helper ;;
        esac
        sign_local --entitlements "$src/chrome/app/$kind-entitlements.plist" "$file"
    elif [ -f "$file" ]; then
        sign_local "$file"
    fi
done
sign_local "$framework"
sign_local --entitlements "$src/chrome/app/app-entitlements.plist" "$app"
codesign --verify --deep --strict --verbose=1 "$app"
tools/publish.sh "$app" "$destination"
echo "Built $destination"
