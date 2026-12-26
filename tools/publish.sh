#!/bin/bash
# The caller owns a temporary directory on the destination volume.
set -euo pipefail
source_app="$1"
destination="$2"
previous="$(dirname "$source_app")/Previous.app"
check_identity() {
    [ ! -L "$1" ] &&
        [ "$(plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist")" = dev.sylvan.Hemium ]
}
check_identity "$source_app" || exit 1
if [ -e "$destination" ] || [ -L "$destination" ]; then
    if ! check_identity "$destination"; then
        echo "Refusing to replace an unrelated bundle at $destination" >&2
        exit 1
    fi
    if pgrep -f -x "$destination/Contents/MacOS/Hemium( .*)?" > /dev/null; then
        echo "Close the running copy of $destination before replacing it." >&2
        exit 1
    fi
    mv "$destination" "$previous"
fi
if ! mv "$source_app" "$destination"; then
    if [ -d "$previous" ]; then mv "$previous" "$destination"; fi
    exit 1
fi
