#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
workspace="$root/.build/upstream"
_root_dir="$workspace/helium-macos"
export PATH="$root/.build/venv/bin:$PATH"
export DEPOT_TOOLS_UPDATE=0
source "$_root_dir/devutils/shared.sh"

"$root/tools/overlay.sh" "$_src_dir" "$workspace/pristine"

sync_resource() {
    if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi
}
for name in Assets.car app.icns; do
    sync_resource "$root/.build/icons/$name" "$_src_dir/chrome/app/theme/chromium/mac/$name"
done

# Use a monolithic release framework. Avoid LTO, debug symbols, and remote
# builds so a clean Chromium build fits on a single developer laptop.
mkdir -p "$_out_dir"
{
    sed -e 's/^symbol_level=1$/symbol_level=0/' "$_main_repo/flags.gn"
    cat "$_root_dir/flags.macos.gn"
    cat "$root/tools/args.gn"
} >"$workspace/args.gn"
sync_resource "$workspace/args.gn" "$_out_dir/args.gn"
gn_gen
export SISO_PATH="$_siso_path"
cd "$_src_dir"
exec nice -n 10 python3 "$_depot_tools_dir/autoninja.py" -C out/Default -j "${JOBS:-12}" chrome
