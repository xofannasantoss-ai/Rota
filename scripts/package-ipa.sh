#!/usr/bin/env bash
set -euo pipefail
APP="${1:?path to Rota.app required}"
OUTPUT="${2:?output IPA required}"
[[ -d "$APP" && -f "$APP/Info.plist" && -x "$APP/Rota" ]] || { echo "Invalid iOS application"; exit 1; }
file "$APP/Rota" | grep -q 'Mach-O.*arm64'
mkdir -p "$(dirname "$OUTPUT")"
OUTPUT="$(cd "$(dirname "$OUTPUT")" && pwd)/$(basename "$OUTPUT")"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/Payload"
ditto "$APP" "$WORK/Payload/Rota.app"
rm -f "$OUTPUT"
(cd "$WORK" && /usr/bin/zip -qry "$OUTPUT" Payload)
unzip -t "$OUTPUT"
unzip -Z1 "$OUTPUT" | grep -Fx 'Payload/Rota.app/Info.plist'
echo "Created $OUTPUT (unsigned; sign using a compatible installer)"
