#!/bin/sh
# Copies the license of every third-party component that ends up inside the app into <out_dir>.
# The core must be built first (it fetches the dependency sources into core/build/_deps).
set -eu
OUT="${1:?usage: collect_licenses.sh <out_dir>}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEPS="$ROOT/core/build/_deps"
mkdir -p "$OUT"
copy() { # copy <name> <file>
  if [ -f "$2" ]; then cp "$2" "$OUT/$1"; else echo "warning: missing license for $1 ($2)" >&2; fi
}
copy DevilutionX-LICENSE.md   "$ROOT/vendor/devilutionx/LICENSE.md"
copy mpqfs-LICENSE.txt        "$(ls "$DEPS"/mpqfs-src/LICENSE* | head -1)"
copy SDL_image-LICENSE.txt    "$(ls "$DEPS"/sdl_image-src/LICENSE* "$DEPS"/sdl_image-src/COPYING* 2>/dev/null | head -1)"
copy SheenBidi-LICENSE.txt    "$(ls "$DEPS"/sheenbidi-src/LICENSE* | head -1)"
copy libsmackerdec-LICENSE.txt "$(ls "$DEPS"/libsmackerdec-src/COPYING* "$DEPS"/libsmackerdec-src/LICENSE* 2>/dev/null | head -1)"
copy sol2-LICENSE.txt         "$(ls "$DEPS"/sol2-src/LICENSE* | head -1)"
copy magic_enum-LICENSE.txt   "$(ls "$DEPS"/magic_enum-src/LICENSE* | head -1)"
copy unordered_dense-LICENSE.txt "$(ls "$DEPS"/unordered_dense-src/LICENSE* | head -1)"
copy SDL2-LICENSE.txt         "/opt/homebrew/opt/sdl2/LICENSE.txt"
copy libpng-LICENSE.txt       "/opt/homebrew/opt/libpng/LICENSE"
# Lua keeps its notice at the end of lua.h.
LUAH="$(find "$DEPS/lua-src" -name lua.h | head -1)"
sed -n '/^\* Copyright (C) 1994/,/\*\*\*\*\*\*\*\*/p' "$LUAH" | sed 's/^\* \{0,1\}//' > "$OUT/Lua-LICENSE.txt"
ls "$OUT"
