#!/usr/bin/env bash
# Adds the last releases for older macOS versions to a freshly generated appcast.
# generate_appcast keeps only the newest item, which would leave macOS 14-25 without an update.
# Usage: append-legacy-appcast-items.sh <appcast.xml>
set -euo pipefail

APPCAST_PATH="${1:?appcast path is required}"
LEGACY_ITEMS_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/appcast-legacy-items.xml"

if [[ "$(grep -c "</channel>" "$APPCAST_PATH")" != "1" ]]; then
    echo "Expected exactly one </channel> line in $APPCAST_PATH." >&2
    exit 2
fi

while IFS= read -r legacy_version; do
    if grep -qF "$legacy_version" "$APPCAST_PATH"; then
        echo "Appcast already contains a legacy version: $legacy_version" >&2
        exit 2
    fi
done < <(grep -o "<sparkle:version>[^<]*</sparkle:version>" "$LEGACY_ITEMS_PATH")

MERGED_PATH="$(mktemp "$APPCAST_PATH.XXXXXX")"
trap 'rm -f "$MERGED_PATH"' EXIT

awk -v items="$LEGACY_ITEMS_PATH" '
    /<\/channel>/ { while ((getline line < items) > 0) print line }
    { print }
' "$APPCAST_PATH" > "$MERGED_PATH"

xmllint --noout "$MERGED_PATH"
# Overwrite in place so the appcast keeps its file permissions.
cat "$MERGED_PATH" > "$APPCAST_PATH"
