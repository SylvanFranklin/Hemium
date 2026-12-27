#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
workspace="$root/.build/upstream"
_root_dir="$workspace/helium-macos"
# Siso's job count does not constrain worker pools spawned by each action.
# Keep the limits local to this build. JOBS=0 would request automatic sizing.
jobs="${JOBS:-6}"
case "$jobs" in
    [1-7]) ;;
    *) echo 'JOBS must be between 1 and 7 for a local Hemium build.' >&2; exit 2 ;;
esac
export PYTHON_CPU_COUNT=2
export PATH="$root/.build/venv/bin:$PATH"
export DEPOT_TOOLS_UPDATE=0
source "$_root_dir/devutils/shared.sh"

if pgrep -x siso > /dev/null; then
    echo 'A Siso build is already active. Wait for it before building Hemium.' >&2
    exit 1
fi
"$root/tools/overlay.sh" "$_src_dir" "$workspace/pristine"

sync_resource() {
    if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi
}
for name in Assets.car app.icns; do
    sync_resource "$root/.build/icons/$name" "$_src_dir/chrome/app/theme/chromium/mac/$name"
done

while read -r icon target; do
    case "$icon" in
        generated/product_icon/*.png)
            sync_resource "$root/.build/icons/$icon" "$_src_dir/$target" ;;
    esac
done < "$_main_repo/resources/helium_resources.txt"

# Use Chromium's ARM64 profile and ThinLTO for the release framework.
# Precompile WebUI scripts against the matching V8 snapshot on macOS.
mkdir -p "$_out_dir"
{
    sed -e 's/^symbol_level=1$/symbol_level=0/' \
        -e 's/^enable_webui_generate_code_cache=false$/enable_webui_generate_code_cache=true/' "$_main_repo/flags.gn"
    cat "$_root_dir/flags.macos.gn"
    cat "$root/tools/args.gn"
} >"$workspace/args.gn"
sync_resource "$workspace/args.gn" "$_out_dir/args.gn"
gn_gen
# Confirm the generated commands, including when rebuilding from a cache.
if ! awk '/blink.*generate_bindings.py .*--web_idl_database/ {
    found = 1
    if ($0 !~ / --single_process /) invalid = 1
} END { exit (!found || invalid) }' "$_out_dir/toolchain.ninja"; then
    echo 'Blink bindings must run in single-process mode.' >&2
    exit 1
fi
if ! awk '/^pool build_toolchain_link_pool$/ {
    if ((getline) > 0 && $1 == "depth" && $2 == "=" && $3 == "1") valid = 1
} END { exit !valid }' "$_out_dir/build.ninja"; then
    echo 'This local build requires a single link job.' >&2
    exit 1
fi
# A seventh job is opt-in for incremental builds. Keep clean builds at
# six or fewer, even when requested, until all Blink bindings are on disk.
if [ "$jobs" -eq 7 ]; then
    if [ "$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null)" != 1 ] ||
       ! python3 - "$_out_dir" <<'PY'
from pathlib import Path
import sys

out = Path(sys.argv[1])
prefix = "build phony/third_party/blink/renderer/bindings/generate_bindings_"
with (out / "toolchain.ninja").open() as rules:
    groups = [line.split(": phony ", 1)[1].split() for line in rules
              if line.startswith(prefix) and ": phony gen/" in line]
ready = len(groups) == 11 and all((out / path).is_file() for group in groups for path in group)
sys.exit(0 if ready else 1)
PY
    then
        echo 'Using six jobs until Blink is ready and memory pressure is normal.'
        jobs=6
    fi
fi
echo "Starting Siso with $jobs local jobs, single-process Blink and one linker."
export SISO_PATH="$_siso_path"
cd "$_src_dir"
# With PYTHON_CPU_COUNT=2, autoninja discards a -j value larger than two.
# Pass Siso its own limit so it never falls back to the host core count.
exec nice -n 10 python3 "$_depot_tools_dir/autoninja.py" -C out/Default "-local_jobs=$jobs" chrome
