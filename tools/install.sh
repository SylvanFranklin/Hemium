#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
applications="$HOME/Applications"
mkdir -p "$applications"
stage="$(mktemp -d "$applications/.hemium-install.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
ditto --norsrc --noextattr .build/Hemium.app "$stage/Hemium.app"
codesign --verify --deep --strict --verbose=1 "$stage/Hemium.app"
tools/publish.sh "$stage/Hemium.app" "$applications/Hemium.app"
echo "Installed $applications/Hemium.app"
