#!/bin/bash
# Pinned source archives keep upstream and its generated output out of Git.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
workspace="$root/.build/upstream"
cache="$workspace/downloads"
_root_dir="$workspace/helium-macos"
mkdir -p "$cache" "$_root_dir/helium-chromium"
if [ "$(uname -sm)" != "Darwin arm64" ]; then
    echo 'This build targets Apple silicon Macs.' >&2
    exit 1
fi
if ! xcrun metal -v >/dev/null 2>&1; then
    echo 'The Metal toolchain is required. Run xcodebuild -downloadComponent MetalToolchain.' >&2
    exit 1
fi
if [ ! -x .build/venv/bin/python3 ]; then
    "${PYTHON:-python3.13}" -m venv .build/venv
fi
export PATH="$root/.build/venv/bin:$PATH"
if ! python3 -c 'import requests, PIL' 2>/dev/null; then
    python3 -m pip install requests pillow
fi

fetch_archive() {
    local file="$cache/$1" url="$2"
    if [ ! -s "$file" ]; then
        curl -fL --retry 4 --speed-limit 2048 --speed-time 90 -C - "$url" -o "$file.partial"
        mv "$file.partial" "$file"
    fi
}
fetch_archive helium-macos.tar.gz https://codeload.github.com/imputnet/helium-macos/tar.gz/b15ddb202e766a91063d7f1ea81e554bebc7225e
fetch_archive helium.tar.gz https://codeload.github.com/imputnet/helium/tar.gz/e90dedf85ec38c4fdf6baf7374faedf627c8c736
for archive in base mac-arm64; do
    file="chromium-159.0.8154.112-$archive.tar.zst"
    fetch_archive "$file" "https://tarballs.imput.net/chromium-159.0.8154.112/$file"
done
(cd "$cache" && shasum -a 256 -c "$root/tools/archives.sha256")
tar -xzf "$cache/helium-macos.tar.gz" -C "$_root_dir" --strip-components=1
tar -xzf "$cache/helium.tar.gz" -C "$_root_dir/helium-chromium" --strip-components=1

# Reuse Helium's own source preparation, including the independent checksums
# for its macOS overlay, onboarding resources and built-in uBlock Origin.
source "$_root_dir/devutils/shared.sh"
_download_cache="$cache"
# Let upstream rewrite the product name and translation fingerprints in one
# pass. Keep Helium's URLs, service names, protocol and attribution intact.
sed -i '' "s/r'Helium'/r'Hemium'/" "$_main_repo/utils/name_substitution_utils.py"
sed -i '' '/^def replacement_sanity()/,/^def parse_args()/s/Helium/Hemium/g' \
    "$_main_repo/utils/name_substitution.py"
branding="$_main_repo/resources/branding"
cp assets/Hemium.png "$branding/app_icon/raw.png"
sed -i '' 's/#3450D1/#870829/' "$branding/product_logo.svg"
sed -i '' 's/0x34, 0x50, 0xD1/0x87, 0x08, 0x29/' "$branding/product_logo_color.icon"
if [ -e "$_src_dir" ]; then
    echo "Source directory exists at $_src_dir. Use make engine to resume an existing build." >&2
    exit 1
fi
destination="$_src_dir"
_src_dir="$_root_dir/build/staging"
_out_dir="$_src_dir/out/Default"
mkdir -p "$_root_dir/build"
if [ -e "$_src_dir" ]; then
    echo "A previous preparation failed. Remove $_src_dir to retry." >&2
    exit 1
fi
prepare_sources true
mv "$_src_dir" "$destination"
touch "$workspace/ready"
