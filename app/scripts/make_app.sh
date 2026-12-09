#!/bin/sh
# Builds "PanterraRosa Ultimate Game Trainer.app" in app/build/: the SwiftUI binary, libdvlcore, and DevilutionX's txtdata.
set -eu
APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$APP_DIR/.." && pwd)"
CONFIG="${1:-release}"

# Build output goes to stderr so stdout carries only the app path (make_dmg.sh reads it).
cmake --build "$ROOT/core/build" --target dvlcore -j 8 >&2
(cd "$APP_DIR" && swift build -c "$CONFIG") >&2

# Assemble and sign outside the project folder: synced folders (iCloud Desktop/Documents) attach attributes
# that codesign rejects. The signed bundle is copied into app/build at the end.
# ".noindex" keeps Spotlight (and Launchpad / app search) from listing the build copy.
FINAL="$APP_DIR/build/app.noindex/PanterraRosa Ultimate Game Trainer.app"
STAGE_DIR="${TMPDIR:-/tmp}/panterrarosa-stage"
OUT="$STAGE_DIR/PanterraRosa Ultimate Game Trainer.app"
rm -rf "$STAGE_DIR" "$FINAL"
mkdir -p "$STAGE_DIR" "$APP_DIR/build/app.noindex"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Frameworks" "$OUT/Contents/Resources/assets"
cp "$APP_DIR/.build/$CONFIG/HeroEditor" "$OUT/Contents/MacOS/HeroEditor"
cp "$ROOT/core/build/libdvlcore.dylib" "$OUT/Contents/Frameworks/"
# Artwork (app/art/build_icons.sh regenerates it) and the About-box credits.
cp "$APP_DIR/art/out/AppIcon.icns" "$APP_DIR/art/out/banner.png" "$APP_DIR/art/out/banner@2x.png" \
   "$APP_DIR/art/out/Credits.rtf" "$OUT/Contents/Resources/"
# All of DevilutionX's own assets (txtdata tables, plus data/inv sprite widths that InitCursor needs).
cp -R "$ROOT/vendor/devilutionx/assets/." "$OUT/Contents/Resources/assets/"
cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>PanterraRosa</string>
  <key>CFBundleDisplayName</key><string>PanterraRosa Ultimate Game Trainer</string>
  <key>CFBundleIdentifier</key><string>local.panterrarosa.trainer</string>
  <key>CFBundleExecutable</key><string>HeroEditor</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHumanReadableCopyright</key><string>Free, non-commercial. Contains DevilutionX code under the Sustainable Use License.</string>
</dict>
</plist>
PLIST
# Make the bundle self-contained: copy the Homebrew libraries libdvlcore links against, point every
# reference at @rpath inside the bundle, and drop the development rpath to core/build.
FW="$OUT/Contents/Frameworks"
for lib in $(otool -L "$FW/libdvlcore.dylib" | awk '/\/opt\/homebrew\// {print $1}'); do
  name="$(basename "$lib")"
  cp -L "$lib" "$FW/$name"
  chmod u+w "$FW/$name"
  install_name_tool -id "@rpath/$name" "$FW/$name"
  install_name_tool -change "$lib" "@rpath/$name" "$FW/libdvlcore.dylib"
done
for rp in $(otool -l "$FW/libdvlcore.dylib" | awk '/LC_RPATH/ {getline; getline; print $2}' | grep /opt/homebrew); do
  install_name_tool -delete_rpath "$rp" "$FW/libdvlcore.dylib"
done
install_name_tool -add_rpath "@loader_path" "$FW/libdvlcore.dylib" 2>/dev/null || true
install_name_tool -delete_rpath "$ROOT/core/build" "$OUT/Contents/MacOS/HeroEditor" 2>/dev/null || true
if otool -L "$FW"/*.dylib "$OUT/Contents/MacOS/HeroEditor" | grep -q /opt/homebrew \
   || otool -l "$FW"/*.dylib "$OUT/Contents/MacOS/HeroEditor" | grep -q "path /opt/homebrew"; then
  echo "error: the bundle still references /opt/homebrew" >&2; exit 1
fi

# Licenses of everything inside the app (DevilutionX's license requires that recipients get its terms).
"$APP_DIR/scripts/collect_licenses.sh" "$OUT/Contents/Resources/Licenses" >/dev/null
for f in LICENSE NOTICE.md; do [ -f "$ROOT/$f" ] && cp "$ROOT/$f" "$OUT/Contents/Resources/Licenses/"; done

# codesign refuses files with Finder info / provenance attributes picked up from copied sources.
xattr -cr "$OUT"
codesign --force --deep --sign - "$OUT" >&2
codesign --verify --deep --strict "$OUT" >&2
ditto --noextattr --norsrc "$OUT" "$FINAL"
# Remove the staging copy and keep the build output out of Launchpad / app search,
# so only the installed copy in /Applications shows up there.
rm -rf "$STAGE_DIR"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$FINAL" >/dev/null 2>&1 || true
echo "$FINAL"
