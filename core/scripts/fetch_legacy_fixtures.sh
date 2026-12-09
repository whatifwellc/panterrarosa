#!/bin/sh
# Downloads the 1997-98 trainer files used by two tests (FORMAT.md Appendix F) from the fan archive they were
# published in, and unpacks only the .ITM/.CHA data files (never the executables in the same zips).
set -eu
DIR="$(cd "$(dirname "$0")/.." && pwd)/tests/fixtures/legacy"
BASE="http://www.guardiansofjustice.com/diablo/Download/Items"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$DIR/itm"
for z in legititem.zip kingaxe.zip cc.zip; do
  curl -fsS -m 60 -o "$TMP/$z" "$BASE/$z"
done
unzip -q -o -j "$TMP/legititem.zip" "*.ITM" -d "$TMP/itm"
unzip -q -o -j "$TMP/kingaxe.zip" "*.ITM" -d "$TMP/itm"
for f in "$TMP"/itm/*.ITM; do
  cp "$f" "$DIR/itm/$(basename "$f" .ITM | tr -c 'A-Za-z0-9\n' '_').ITM"
done
unzip -q -o -j "$TMP/cc.zip" "*ZoMBiE-eX.CHA" -d "$TMP" && mv "$TMP"/*ZoMBiE-eX.CHA "$DIR/zombie_warrior_l42.CHA"
unzip -q -o -j "$TMP/cc.zip" "*InSpEcToR_DeAtH.CHA" -d "$TMP" && mv "$TMP"/InSpEcToR_DeAtH.CHA "$DIR/inspector_hacked_variant.CHA"
echo "$(ls "$DIR/itm" | wc -l | tr -d ' ') .ITM files and 2 .CHA files in $DIR"
