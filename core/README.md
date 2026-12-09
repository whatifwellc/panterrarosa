# dvlcore

The save-editing core of the macOS editor: a shared library with a C API (`include/dvlcore.h`) that links DevilutionX's own
engine code from `../vendor/devilutionx`. Formats are documented in `../docs/FORMAT.md`.

## Build and test

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=RelWithDebInfo
cmake --build build --target dvlcore dvlcore_tests -j
./build/dvlcore_tests
# Also run the checks that need your own game data (co-op join validation, item sizes):
DVL_GAME_DATA="/path/to/folder/with/DIABDAT.MPQ" ./build/dvlcore_tests
```

No system installs are needed beyond what's already present (CMake, Homebrew's SDL2/libpng/zlib). Lua, SDL_image,
SDL_audiolib, GoogleTest and benchmark are built from source inside `build/`. DevilutionX is built `NONET`.

## Safety rules the library enforces

- It opens saves read-only. Writes go to `<save folder>/.dvledit/` first, are re-read and verified file by file,
  then the existing save is copied to the backup folder with a timestamp, and finally the new file is renamed into place.
- Unchanged archive entries are carried forward byte for byte. Unchanged hero fields keep their original bytes.
- Item records are only ever produced by the engine (`SaveHeroItems` on a recreated `Item`), never hand-built.
- It never reads the user's save folder on its own; the engine's pref path points at a private scratch folder.

## Layout

| File | What |
|---|---|
| `src/engine.cpp` | init, game-data loading, mode scoping, data tables |
| `src/archive.cpp` | MPQ + codec read/write, safe write path, hotkeys, stash gold |
| `src/api.cpp` | hero get/set across `hero`, `heroitems`, `game`; simulated load + co-op check |
| `src/items.cpp` | pack/record conversion, describe, ears, forge search, legacy `.ITM`/`.CHA` |
| `tests/` | GoogleTest suite; `tests/fixtures/legacy` holds the 1990s sample files |
