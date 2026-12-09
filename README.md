<p align="center"><img src="app/art/out/banner@2x.png" alt="PanterraRosa's Ultimate Game Trainer" width="900"></p>

# PanterraRosa Ultimate Game Trainer

## A tribute to *BoBaFeTT's Ultimate Game Trainer*, by **Great_BoBaFeTT**

**OGs will remember.** If you played Diablo on Battle.net around 1998–2001, you probably had *BoBaFeTT's Trainer*
open in another window, or you met someone who did.

**If you're new, here's what we know.** Everything below comes from the files that shipped with the trainer itself:
its readme, its "Diablo Codes" notes and its About box.

- **Who:** the author went by **Great_BoBaFeTT**, or just **BoBaFeTT**, and described himself as a level 37 sorcerer.
  His site was *BoBaFeTT's Diablo World* at greatbobafett.com (long gone), and before that a page on xoom.com. Copies
  also travelled through cheat-download sites of the era.
- **What it was:** a Windows trainer for *Diablo* and *Hellfire*. You started the game, alt-tabbed out and ran the
  trainer, and it read and wrote the game's memory directly. It never touched save files. Its main window offered:
  - **Save** and **Restore** your character to a `.CHA` file
  - **Character** (edit stats, level, life, mana, class, name and spell levels)
  - **Gold** (fill every slot with 5000 gold)
  - **Experience** (jump to the next level)
  - **Item** import and export (`.ITM` files)
  - **Auto Load Equipments**
  - a list of built-in hacks, special hacks you configured, and five add-on slots for your own tools
- **His releases, by their original names:**
  - **BoBaFeTT's Ultimate Game Trainer**, simply *BoBaFeTT's Trainer* in its window title (`BoBaFeTT.exe`)
  - the **BoBaFeTT editor** for items
  - the **BoBaFeTT mini trainer** (`BoBaMiNi.zip`)
  - **BoBaHell.hak**, his Hellfire hacks for the GameHack tool
  - **custom.dat**, his file of custom hacks
- **How it started:** BoBaFeTT credited *Enigma's trainer*, whose author released its source, as the idea it grew from.
  In September 1998, with version 4.0, he rewrote it from scratch, and from then on every hack in it was his own.
- **How it grew:**

  | Date | Version | What changed |
  |---|---|---|
  | Sept 1998 | B3B3–B3B5 | A Windows 95 fix, then Diablo 1.07 support (B3B4, 23 Sept 1998), then a new web page |
  | Sept 1998 | 4.0 | The from-scratch rewrite, with a new item editor |
  | Oct 1998 | 4.2–4.6 | Character editor, permanent name change, protection against the item tricks people used to crash games |
  | Nov 1998 | 4.7 | Hellfire support |
  | Mar–Jun 1999 | 5.0–5.6 | The selectable hack list, loadable `.dat` hack files, and the "special hacks" that took your input |
  | Jan 2000 | 6.0 | A proper installer |
  | June 2000 | 6.5 | Diablo 1.08 |
  | — | 6.7 | Every hack added |
  | June 2001 | 6.8 | Diablo 1.09. Its readme said the hacks would return in the next version, which as far as we know never came out. That's the last trace of it we have |
- **The era:** this was early Battle.net, where crashing games, duping and fake ears were common. The trainer shipped
  with plenty of anti-crash protection, alongside player-versus-player hacks. His notes end by telling readers who
  wanted to learn hacking to study Intel assembly.

**PanterraRosa** keeps the spirit and the tools you'd want for your own heroes, in single player and in co-op with
friends. It leaves the griefing behind, and it's rebuilt for macOS on top of DevilutionX. None of BoBaFeTT's code or
artwork is used. The pink panther is our own. If you know what became of Great_BoBaFeTT, we'd love to credit him
properly.

---

## What it is

A native macOS hero and item editor for **Diablo** and **Hellfire** saves made by
[DevilutionX](https://github.com/diasurgical/DevilutionX). Instead of hacking the running game's memory like the
1990s trainers, it edits your save files using DevilutionX's own code. Every item it creates comes out of the game's
real item generator, so the game treats it like a genuine drop, in single player and in co-op.

For offline single-player and co-op with friends. Free and non-commercial (see [Notices](#notices)).

### Screenshots

| Character | Inventory |
|---|---|
| ![Character tab: stats with class limits, level, experience, life and mana](docs/screenshots/character.png) | ![Inventory tab: equipment and backpack drawn with the game's own item art](docs/screenshots/inventory.png) |
| **Item Forge** | **Special** |
| ![Item Forge: pick a base item, prefix and suffix, then search for a seed the game turns into that item](docs/screenshots/forge.png) | ![Special tab: spell hot keys, ears and town stairs](docs/screenshots/special.png) |

---

## Contents

1. [What you need](#what-you-need)
2. [Install](#install)
3. [First launch](#first-launch)
4. [The golden rules](#the-golden-rules)
5. [Using the editor](#using-the-editor): Character · Inventory · Item Forge · Special · Save / Restore
6. [What the game ignores or changes](#what-the-game-ignores-or-changes)
7. [Backups and undo](#backups-and-undo)
8. [Troubleshooting](#troubleshooting)
9. [Getting the game data from GOG](#getting-the-game-data-from-gog)
10. [Building from source](#building-from-source)
11. [Project layout](#project-layout)
12. [Notices](#notices)

---

## What you need

- **A Mac with Apple Silicon** (M1 or later), **macOS 14 Sonoma or newer**.
- **DevilutionX** for macOS: the [official release](https://github.com/diasurgical/DevilutionX/releases), or build
  it yourself.
- **Your own copy of Diablo's data files.** DevilutionX contains no Blizzard content. You need `DIABDAT.MPQ`, plus
  `hellfire.mpq`, `hfmonk.mpq`, `hfmusic.mpq` and `hfvoice.mpq` for Hellfire. The GOG release has all of them: see
  [Getting the game data from GOG](#getting-the-game-data-from-gog).
- **At least one hero** created in DevilutionX. The editor edits heroes; it doesn't create them from scratch.

## Install

1. Open `PanterraRosa-Ultimate-Game-Trainer.dmg` and drag **PanterraRosa Ultimate Game Trainer** into **Applications**.
2. The first time, **right-click the app → Open → Open**. The app is free and unsigned (no paid Apple developer
   certificate), so macOS asks once.

## First launch

The editor looks in DevilutionX's standard Mac folder:

```
~/Library/Application Support/diasurgical/devilution/
```

That folder holds your saves (`single_0.sv`, `multi_0.sv`…) and, usually, your game data (`DIABDAT.MPQ`). Keep saves
somewhere else too (for example a copy of the game started with `--save-dir`)? Press the **folder button** in the
toolbar to list that folder as well; heroes are then grouped by folder, and each folder keeps its own backups. The
bottom of the hero list shows the game data status:

| Status | Meaning |
|---|---|
| ✅ **Game data loaded (with Hellfire)** | Everything works: item icons, inventory sizes, co-op checks |
| ⚠️ **No DIABDAT.MPQ** | Editing works, but there are no item icons, every item counts as 1×1, and the co-op check is skipped. Put your `.mpq` files in the folder above |

Heroes are listed by type: **Single player** and **Multiplayer**. Each line shows level, class, Hellfire or Diablo, and
whether the hero has a **saved game**. Click a hero to edit it.

## The golden rules

1. **Quit DevilutionX before you save.** The game writes its own saves while it runs and would overwrite your edits.
   The editor refuses to save while DevilutionX is open.
2. **Nothing is written until you press Save** (⌘S or the toolbar button). **Revert** discards all unsaved edits.
3. **Every save makes a backup first**, in
   `~/Library/Application Support/PanterraRosa/Backups/<save name>/`. The new file is checked before it
   replaces the old one. If anything fails, the original stays untouched.
4. **Watch the warnings at the top of the window.** The editor runs the game's own loading code on your edits before
   you save, and lists anything the game would change or reject, for example *"Strength will load as 250, not 255"*.
5. **Single-player heroes with a saved game have two copies.** *Load Game* uses the saved game; *New Game* uses the
   hero. The editor updates both. A note at the top says so.

## Using the editor

### Toolbar

| Button | What it does |
|---|---|
| 🔒 **Unlocked** | Off by default: values stay within the game's legal limits. On: you can go beyond them (class change, blank name, stats above the formula, indestructible items…). The game may clamp some of these, and co-op players may refuse the hero. The warnings tell you which |
| ↩︎ **Revert** | Throws away unsaved edits |
| ⬇︎ **Save** (⌘S) | Backs up, writes and verifies the save |

### Character

Laid out like the original trainer's *Character Attributes* window.

- **Name Change:** up to 31 characters. Ears dropped by this hero carry the name.
- **Character Class:** unlocked mode only. Stats are clamped to the new class's maximums.
- **Character Stats:** the **Base** value you edit, the **Class max**, and the **Now** value with equipment, as the
  game computes it. **Max** / **Max all** set stats to the class maximum.
- **Level and Experience:** **Level Up** adds a level, 5 stat points and the matching experience. **Experience to next
  level** sets experience one point short of levelling up.
- **Life and Mana:** with *Keep in step* on, changing level, Vitality or Magic recalculates base life and mana with the
  game's formula. Co-op players reject heroes above that formula.
- **Gold:** **Change all empty slots to 5000 gold** fills every free inventory cell with a full gold pile, like the
  original trainer. For more gold, use the stash on the Special tab.
- **Now (computed by the game):** armor class, chance to hit, damage and resistances, using the same formulas as the
  in-game character panel.
- **Spells:** learn spells, set each spell's level, or **Learn all** / **Edit all spells to level** (0–15).

### Inventory

Equipment slots, the 10×4 backpack and the 8-slot belt, with the game's own item icons.

- **Click an item** to see its full description: name, damage or armor, durability, magic properties, requirements,
  item level and seed. A ✓ means the game will regenerate it exactly. ⚠️ means the game will delete it, or co-op
  players will refuse it.
- **Move:** select an inventory item, then click an empty cell.
- **Belt:** select a potion or scroll, then click an empty belt slot.
- **Side panel buttons:** *Duplicate*, *Equip* / *Unequip*, *Remove*, *Identified*, *Repair*, *Recharge*, and
  *Export Item…* to save it to a `.dvlitem` file.
- **Auto Load Equipments:** fills empty equipment slots with fitting items from the backpack.
- **Import Item…:** adds items from `.dvlitem` files, or from old 1990s trainer `.ITM` files (the editor tells you
  whether an old item was genuine or hacked; hacked ones become what their seed really produces).

### Item Forge

Make exactly the item you want, so that it's indistinguishable from a real drop.

1. **Base item:** search and pick, e.g. *Ring*, *Long War Bow*, *Plate Mail*.
2. **What to make:**
   - **Magic item:** pick a *Source* (monster drop, unique monster drop, or Griswold's premium stock) and an *Item
     level*. Only levels a real monster or shop can produce are offered, so co-op players accept the result. Then pick
     a *Prefix* and/or *Suffix*. Only affixes that can actually roll on that base at that level are listed, with their
     stat ranges. *Best possible values* only accepts the top roll (slower).
   - **Unique item:** pick the unique. The level and the settings that select it are filled in for you.
3. **Find a seed:** the editor runs the game's item generator on billions of seeds, using all your CPU cores, until one
   produces your item. Most combinations take seconds; rare ones with *Best possible values* can take minutes.
4. **Add to inventory**, then **Save**.

### Special

- **Spell hot keys and the readied spell:** set all 12 hot keys (F5–F8 are the first four) and the spell selected
  when you enter the game.
- **Ears:** rename ears you're carrying.
- **Town stairs:** open the Catacombs, Caves and Hell stairs from town. This only works for single-player heroes that
  have a saved game; multiplayer opens them all anyway.
- **Stash gold:** gold in the shared stash, separately for single player and multiplayer. Shops spend stash gold too,
  so this is the "unlimited gold" option. Saved with **Save stash**.
- **Game options (diablo.ini):** *Always see monster health*, *Show monster type*, and *Shrine protection*
  (crippling shrines can't be clicked). These are DevilutionX's own settings, written with a backup.

### Save / Restore

- **Save character to a file…:** exports the hero as it is on disk to a `.dvlhero` file, for safekeeping or to copy to
  another Mac.
- **Restore character from a file…:** puts an exported hero into any slot, single player or multiplayer. If the slot
  is taken, the old hero is backed up first.
- **Load an old trainer .CHA into this hero…:** takes name, class, stats, spells and items from a 1990s `.CHA` file.
  Everything is clamped to legal values and the items are regenerated by the game.
- **Backups of this hero:** every automatic backup, newest first, with **Restore** (which backs up the current file
  first, so it can be undone) and **Show in Finder**.

## What the game ignores or changes

These were checked in the real game. The editor warns about each one before you save.

| Edit | What the game does |
|---|---|
| Base stat above the class maximum | Clamps it to the maximum |
| Experience above the next level's threshold | Caps it |
| Unspent stat points beyond what your stats can still absorb | Cuts them, to 0 if every stat is maxed |
| Spell level above 15 | Caps it at 15 |
| Gold | Counted from the gold piles in your inventory (max 5000 a pile), so edit piles or stash gold |
| An item's damage, armor or magic values | Regenerated from the item's seed on every load: use the Item Forge for different stats |
| Life or mana above the class formula | Loads in single player; co-op players refuse to let you join |
| Hellfire-only items on a Diablo-mode hero | Deleted on load |

The technical details are in [`docs/FORMAT.md`](docs/FORMAT.md).

## Backups and undo

- Backups: `~/Library/Application Support/PanterraRosa/Backups/<save name>/<save name>.<date-time>.bak`
- Restore one from **Save / Restore → Backups of this hero**, or copy the `.bak` file back over the save while
  DevilutionX is closed (rename it to `single_0.sv` or whatever the original name was).
- `diablo.ini` backups are in the same Backups folder, under `diablo.ini/`.

## Troubleshooting

| Problem | Fix |
|---|---|
| "The app can't be opened" | Right-click → Open → Open (first launch only) |
| No heroes listed | Create a hero in DevilutionX first, then press ↻ Refresh. If the game keeps its saves somewhere else (`--save-dir`, or a portable `diablo.ini` next to the game), add that folder with the folder button |
| No item icons, or "No DIABDAT.MPQ" | Put `DIABDAT.MPQ` (and the Hellfire `.mpq` files) in `~/Library/Application Support/diasurgical/devilution/` and restart the editor |
| "DevilutionX is running. Quit it first" | Quit the game completely, then Save again |
| An edit "didn't stick" in game | Check the warnings: the game clamps some values. For single-player heroes, *Load Game* uses the saved game (the editor updates it too) |
| Co-op line says "needs DIABDAT.MPQ" | The co-op check measures items with the game's graphics. Add your game data |
| Something went wrong | Restore the last backup from the Save / Restore tab |

## Getting the game data from GOG

GOG sells *Diablo + Hellfire* as a Windows installer, but you don't need Windows to get the data files out:

```sh
brew install innoextract
innoextract -e -I DIABDAT.MPQ -I hellfire/hellfire.mpq -I hellfire/hfmonk.mpq \
  -I hellfire/hfmusic.mpq -I hellfire/hfvoice.mpq -d ~/Downloads/diablo-data \
  ~/Downloads/setup_diablo_1.09_hellfire_*.exe
mkdir -p ~/Library/Application\ Support/diasurgical/devilution
cp -n ~/Downloads/diablo-data/DIABDAT.MPQ ~/Downloads/diablo-data/hellfire/*.mpq \
  ~/Library/Application\ Support/diasurgical/devilution/
```

DevilutionX and the editor both find the files there. The installer is only read, never run.

## Building from source

Requirements: Xcode (or the Command Line Tools) with Swift 5.10+, CMake, and Homebrew's `sdl2` and `libpng`.
Everything else (Lua, SDL_image, GoogleTest…) is downloaded into the build folder.

```sh
git clone --recursive <this repository>
cd <repository>

# 1. Core library (C++, links DevilutionX's engine code) and its tests
cmake -S core -B core/build -DCMAKE_BUILD_TYPE=RelWithDebInfo
cmake --build core/build --target dvlcore dvlcore_tests -j
core/build/dvlcore_tests
# With your game data, also run the checks that need it (co-op validation, item sizes):
DVL_GAME_DATA="$HOME/Library/Application Support/diasurgical/devilution" core/build/dvlcore_tests
# Optional: the 1990s trainer files used by two tests (downloaded, not redistributed)
core/scripts/fetch_legacy_fixtures.sh

# 2. The app (self-contained .app bundle in app/build/app.noindex/)
app/scripts/make_app.sh
# …or a disk image:
app/scripts/make_dmg.sh
```

Testing against a scratch save folder instead of your real one:

```sh
open -n --env DVL_SAVE_DIR=/path/to/test/saves "app/build/app.noindex/PanterraRosa Ultimate Game Trainer.app"
```

## Project layout

| Path | What |
|---|---|
| `app/` | The SwiftUI app and its build scripts |
| `core/` | `libdvlcore`: the C API (`core/include/dvlcore.h`) over DevilutionX's engine code, plus tests |
| `vendor/devilutionx/` | DevilutionX, unmodified (git submodule, pinned) |
| `docs/FORMAT.md` | The save format, item generation and validation, with byte offsets and sources |
| `docs/PARITY.md` | How each feature of the original BoBaFeTT trainer maps onto this editor |
| `docs/BOBAFETT_FEATURES.md`, `docs/BOBAFETT_UI.md` | Reference notes on the original trainer |
| `tools/memmap_offsets.py` | Generates the offset tables in FORMAT.md from DevilutionX's own byte maps |
| `LICENSES/` | License texts of every component inside the app |

## Notices

Free, non-commercial fan software, not affiliated with Blizzard, GOG or the DevilutionX project. **No game data is
included:** you need your own copy of Diablo. This project's own code is MIT licensed, but the app contains
DevilutionX code under the **Sustainable Use License**, so the app itself may only be shared free of charge and for
non-commercial use. Details in [`NOTICE.md`](NOTICE.md) and [`LICENSE`](LICENSE).
