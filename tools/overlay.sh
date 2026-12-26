#!/bin/bash
# Apply our changes to fresh copies of the few upstream files we modify.
# Avoid timestamp churn, and let removed patches revert cleanly on rebuild.
set -euo pipefail
cd "$(dirname "$0")/.."
src="$1"
pristine="$2"
mkdir -p "$pristine"
stage="$(mktemp -d "$pristine-apply.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
for change in patches/*.patch; do
    while IFS= read -r file; do
        if [ ! -f "$pristine/$file" ]; then
            mkdir -p "$pristine/$(dirname "$file")"
            cp "$src/$file" "$pristine/$file"
        fi
    done < <(sed -n -e 's|^--- a/||p' "$change")
done
cp -R "$pristine/." "$stage/"
for change in patches/*.patch; do
    patch --batch --forward --fuzz=0 --no-backup-if-mismatch -p1 -d "$stage" < "$change"
done
while IFS= read -r -d '' input; do
    target="$src/${input#"$stage"/}"
    if ! cmp -s "$input" "$target"; then
        cp "$input" "$target"
    fi
done < <(find "$stage" -type f -print0)
