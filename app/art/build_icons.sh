#!/bin/sh
# Renders the artwork (make_art.swift) and builds AppIcon.icns. Outputs are committed in app/art/out/.
set -eu
ART="$(cd "$(dirname "$0")" && pwd)"
swift "$ART/make_art.swift" "$ART/out" >/dev/null
SET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$ART/out/icon_1024.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$ART/out/icon_1024.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$ART/out/AppIcon.icns"
echo "$ART/out/AppIcon.icns"
