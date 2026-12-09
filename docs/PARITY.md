# BoBaFeTT parity: what maps to a save edit, and what needs engine changes

Spec: `docs/BOBAFETT_FEATURES.md`.
Source checked: `vendor/devilutionx` @ `2a42e98`. File and line references are to `Source/` unless marked otherwise.

The original trainer patched a running Diablo's memory. This editor only edits save files, so every
feature falls into one of these groups:

| Tag | Meaning |
|---|---|
| **SAVE** | A pure save edit. Legal for the engine, and survives SP load and co-op join |
| **SAVE·U** | A save edit the engine accepts, but outside legal values. Available only behind the **Unlocked** toggle, with a warning that co-op peers may reject the hero or disable the item |
| **ITEM** | Done by forging a genuine item (seed search) that gives the effect |
| **INI** | Already a DevilutionX option in `diablo.ini`. The editor can switch it on (with a backup of the ini) |
| **MOD** | Doable as a DevilutionX Lua mod in release builds (`assets/lua/mods`, `devilutionx.events`) |
| **DEV** | Exists in DevilutionX's debug-build Lua console (`Source/lua/modules/dev/…`) |
| **ENGINE** | Needs C++ changes to DevilutionX |
| **N/A** | Not applicable, or already the default |

Save edits in single-player with a game in progress are written to **both** `hero` and the player block in
`game` (FORMAT.md §6). Offsets for the extra fields used here (Diablo / Hellfire, relative to the player block):
`_pRSpell` 0xB4, `_pRSplType` 0xB8, `_pSplHotKey[4]` 0x124, `_pSplTHotKey[4]` 0x134, `_pLightRad` 0x13E,
resists 0x1C9–0x1CB, `_pLvlVisited` 0x1F4, `pTownWarps` 0x5478 / 0x5568, `pManaShield` 0x547C / 0x556C.

---

## 1. Save / Restore tabs

| Feature | Verdict | How |
|---|---|---|
| Save character to file | **SAVE** | Export the hero: the decoded `hero` + `heroitems` + `hotkeys`, plus the `game` player block if there is one, in our own container. Magic `DVXCHAR1`, with a version and a CRC |
| Restore from file into any slot | **SAVE** | Builds a fresh `single_N.sv` / `multi_N.sv`. It goes into an empty slot, or overwrites a slot after a backup |
| Character picker (name, class, level) | **SAVE** | Hero list (Phase 3) |
| "Change character before game starts" | N/A | Inherent: we edit saves while the game is closed. The app refuses to write if DevilutionX is running |
| Import original `.CHA` (`DIABLO CHAR FILE`) | **SAVE** (layout confirmed, reader done) | Likely a 1997 `PlayerStruct` dump. DevilutionX's `game` player block *is* that layout (memory map `player.txt`), so we can read the stats and **re-forge items from (idx, seed, createInfo)** rather than trusting the stored stats. Needs one real `.CHA` to confirm the header length |

## 2. Gold and Experience tabs

| Feature | Verdict | How |
|---|---|---|
| "Change all gold slots to 5000" | **SAVE** | Fill every empty inventory cell with a 5000-gold pile (10000 in Hellfire; `ValidatePlayer`, `player.cpp:1394`). Each pile gets a unique seed; `VerifyGoldSeeds` would re-roll duplicates anyway. Max 40 × 5000 |
| "Exp to next level" | **SAVE** | Set exp = threshold(level) − 1, or level up and recompute HP/mana bases with the engine's `calculateBaseLife/Mana` |

## 3. Character Attributes editor

| Feature | Verdict | How / caveat |
|---|---|---|
| Name change / Permanent name | **SAVE** | `pName` + the `game` copy. "Blank name" is **SAVE·U**: the hero list and multiplayer chat need a name |
| Character class | **SAVE·U** | Clamped on load. Class sets max stats, HP/mana formula and skill, so the editor re-clamps stats and recomputes bases. Bard/Barbarian need Hellfire and their options enabled |
| Str/Mag/Dex/Vit **Base** | **SAVE** | Capped to the class max by default; unlocked mode still can't exceed the clamp in `UnPackPlayer` |
| Str/Mag/Dex/Vit **Now** | Read-only | Derived from base + items by `CalcPlrInv`. Shown, not edited. Change it with items (**ITEM**) |
| Level / Level Up | **SAVE** | 1–50, with exp moved into the level's range and HP/mana bases recomputed (co-op join requires base ≤ formula, `pack.cpp` `UnPackNetPlayer`) |
| Life/Mana **Base** | **SAVE** (≤ formula) / **SAVE·U** (above it: fine in SP, co-op join rejected) | |
| Life/Mana **Now** | **SAVE** | Current HP/mana, within `[1, max]` |
| Position / dungeon level | **SAVE·U**, limited | MP heroes always start in town. For SP saves the dungeon level is the game's `currlevel` plus saved level files, so moving it is unsafe. Read-only by default |
| % Resist Fire/Magic/Lightning | **ITEM** | Derived from items and capped at 75 (`MaxResistance`, `player.h:41`; clamp at `items.cpp:2657`). Use the forge (e.g. "of the Zodiac" / resist-all affixes) |
| Right-hand min/max damage | **ITEM** | Derived from the weapon. Use the forge |
| Spell levels | **SAVE** | `pSplLvl` / `pSplLvl2` + the game copy, 0–15 (`MaxSpellLevel`); learnable spells only |

## 4. Items Modification tab

| Feature | Verdict | How |
|---|---|---|
| Save Changes / Cancel | **SAVE** | Edits are staged in memory. Save = backup + write |
| Export item | **SAVE** | Our file: magic `DVXITEM1` + `ItemPack` (idx, createInfo, seed, dwBuff, dur, charges, identified) + a Hellfire flag. Only those inputs, never the stats |
| Import item into a chosen cell | **SAVE** | Recreated with `RecreateItem`, then placed with real item sizes (needs `DIABDAT.MPQ`, FORMAT.md §9). It replaces the original's "put gold in the empty box" trick with drag-and-drop |
| Import original `ITM01` files | **SAVE** (layout confirmed, reader done; 72/73 samples verified) | Probably a vanilla `ItemStruct` (= our 368-byte item record, Appendix C), which already carries `_iSeed`, `_iCreateInfo` and `IDidx`, so we re-forge from those. Needs one real file to confirm |
| Auto Load Equipments | **SAVE** | Move the best usable item for each body slot from the inventory (same class/stat rules as `CanEquip`) |

## 5. Special Hacks (extra input)

| Feature | Verdict | How |
|---|---|---|
| Change the name on your dropped ear | **SAVE** | Ears are made from the dying player's `_pName`, so this is the name change above. The editor can also rename **ear items** in your inventory: the name is packed into the `ItemPack` fields (`UnPackItem` ear branch, `pack.cpp`) |
| Set current spell on entering game | **SAVE** | `hotkeys` file: readied spell + type (`SaveHotkeys`, `loadsave.cpp:2393`), plus `_pRSpell`/`_pRSplType` in `game` |
| Spell hotkeys before the game starts | **SAVE** | `hotkeys` holds **12** slots (`NumHotkeys`, `player.h:45`). F5–F8 are the first 4, which are also mirrored in `game` |

## 6. Add-Ons and Custom Hacks

| Feature | Verdict | How |
|---|---|---|
| Add-On slots (external program edits the character) | **SAVE**, optional | Run a user-chosen tool with an exported hero file path. Re-import it only after it passes our validation (legal mode) and with a diff preview |
| Custom hacks (offset/length/data) | **SAVE·U**, optional | "Raw field patch": a hex edit of decoded `hero` / `game` fields using the FORMAT.md offset tables, named and saved as presets. Backup first, with field names shown for each offset |

## 7. "Good fit" hack toggles

| Hack | Verdict | Notes |
|---|---|---|
| Get All Spells | **SAVE** | Set `_pMemSpells` bits for every learnable spell (`GetSpellBookLevel ≠ −1`; Apocalypse/Nova only in Hellfire, `pack.cpp` `UnPackPlayer`). Optional levels 1–15 |
| Spell level 23 (38 total) when worn | **ITEM** up to the real max / **ENGINE** for 23 | Base is capped at 15 (`ValidatePlayer`). Item `+spell levels` comes from genuine affixes only ("of the Magi"-style; Hellfire). Forge the best legal ones. 23 needs an engine change |
| Max Resist All 127% | **ITEM** (to 75%) / **ENGINE** (127) | The 75 cap is in `CalcPlrItemVals` (`items.cpp:2657`) |
| All items indestructible | **SAVE·U** | `bMDur = 255` = `DUR_INDESTRUCTIBLE` (`items.h:34`), accepted as-is by `UnPackItem`. Also **ITEM**: genuine "Indestructible" uniques/affixes |
| Max light radius | **ITEM** | `_pLightRad` is recomputed from items (`items.cpp:2572`). Forge "+light" affixes. Writing the save field alone is overwritten |
| Unlimited gold | **SAVE** | Shops spend `_pGold + Stash.gold` (`stores.cpp:486`, `2704`). The stash gold is a `u32` in `stash.sv` (`spstashitems` / `mpstashitems`) and isn't clamped on load (`LoadStash`). Default 1,000,000; unlocked up to 2^31−1 |
| Unlimited belt | **MOD** (partial) | `OnItemUse` can cancel consumption (`inv.cpp:2181`). The mod then calls `restoreFullLife/Mana`, so healing, mana and rejuvenation potions never run out. Scrolls/elixirs would need **ENGINE** |
| Equip anything anywhere | **ENGINE** | The save *can* hold wrong items in body slots (`UnPackPlayer` doesn't check), but co-op join rejects it (`UnPackNetPlayer` slot checks) and requirements still disable it. Not offered as a save edit |
| Fastest hit recovery | **ITEM** | `ItemSpecialEffect::FastestHitRecovery` (`player.cpp:2619`) comes from genuine affixes. It's a forge preset |
| Cast with any mana | **ENGINE** | `CheckSpell` (`spells.cpp:181`) |
| Cast spells in town | **ENGINE** | `isAllowedInTown` checks (`player.cpp:3143`, `inv.cpp:2057/2192`, `msg.cpp:1709`) |
| God mode from monsters | **DEV** / **ENGINE** | `dev.player.god()` in debug builds (`DebugGodMode`, `monster.cpp:1185`, `missiles.cpp`). Not possible as a save edit: `_pInvincible` is a transient death/level-change flag that only blocks PvP hits (`player.cpp:694`) |
| Godly mana (God Mode + Mana Shield) | **DEV**/**ENGINE**, with a partial **SAVE** | An active Mana Shield survives via `pManaShield` in `game` only (the `hero` copy is never read, FORMAT.md §10) |
| Resurrect with full life/mana | **ENGINE** | Resurrect HP is set in `spells.cpp` `DoResurrect`. A **MOD** could top up on `GameStart` only |
| See monster HP and resistances | **INI** | `Gameplay.enemyHealthBar` (`options.h:617`) + `showMonsterType`. Toggle from the app |
| Rogue's trap sight for everyone | **ENGINE** (data) | The `TrapSense` class flag (`tables/playerdat.hpp:40`) comes from `classes/<cls>/attributes.tsv`. Possible as a data mod that overrides class TSVs, but that changes the game for every hero. Out of scope for now |
| Walk / see through walls | **DEV** (see: `dev.display.vision`, `fullbright`) / **ENGINE** (walk) | |
| Get into any level | **SAVE** (SP with a saved game) / N/A (MP) | Set `pTownWarps` bits 0/1/2 (Catacombs/Caves/Hell) in the `game` player block (`IsWarpOpen`, `levels/trigs.cpp:79`). The `hero` pack copy is never read (FORMAT.md §10), so a SP hero *without* a saved game can't keep them. MP already opens all warps. `dev.level.warp` in debug builds |
| Shrine protection | **INI** (mostly) | `Gameplay.disableCripplingShrines` makes crippling shrines, the goat shrine and cauldrons unclickable (`objects.cpp:2674`). Burning cross traps are **ENGINE** |
| No life cost for Blood Star / Bone Spirit | **ENGINE** | `spells.cpp:169` (Bone Spirit cost), `missiles.cpp:917` |
| Dupe items | **SAVE** | Duplicate into a free cell, with a new seed for gold. Other items keep their seed (identical copies are legit; DevilutionX has no dupe check). Uniques too |
| Automap on when entering a game | **ENGINE** | Not persisted; `AutomapActive` is reset per game |
| Show the player's dungeon level in chat | **ENGINE** | |
| Play off the hard drive (no-CD) | N/A | DevilutionX already runs from `DIABDAT.MPQ` |

The crash-fix patches are **N/A** (fixed upstream). The PvP griefing features are **excluded** per the spec.

---

## 8. What needs engine changes (if you ever want them)

Grouped by the smallest change, all local to SP/co-op. None of these will be built by the editor.

1. **Cheat options build**: a small patch adding `[Cheats]` options to `diablo.ini`, read in:
   `CheckSpell` (any mana), the four `isAllowedInTown` sites (cast in town), the `MaxResistance` clamp
   (127%), the spell-level cap, `DoResurrect` (full life/mana), Blood Star/Bone Spirit cost, burning
   cross traps, belt consumption (`UseInvItem`), equip-slot checks (`CanEquip`), and automap on start.
2. **Debug build only**: god mode, invisibility, vision, fullbright and level warp already exist in the dev
   Lua console (`-DCMAKE_BUILD_TYPE=Debug`). No code changes needed.
3. **Lua mod (release builds)**: unlimited potions via `OnItemUse`, and a full top-up on `GameStart`.

Option 1 would be a fork of DevilutionX. If you want it, it should be a separate phase, and co-op
peers would need the same build.

---

## 8a. Confirmed from the extracted trainer (static only, never run)

I extracted `data1.cab` with `unshield` 1.6.2 into a scratch folder: `BoBaFeTT.exe` (PE32, MFC), `readme.txt`,
`Diablo Codes.txt`, `gamehelp.hlp` (WinHelp, Jan 1997), `MFC42.DLL` and `msvcrt.dll`.

- **The feature list is confirmed** against the strings in the binary: "Max Resist All / Makes all your resistances 127%",
  "Spell Level 23 on wearing (38 total) / If your base spells are 15, this adds another 23", "Get All Spells",
  "Place any item like a ring in any wearing spot", "Prevent loss of a spell level when hit Enchanted Shrine", etc.
- **v6.8 caveat (readme):** the 6.8 build for Diablo 1.09 shipped *without* the hacks ("The hacks have not yet been
  added"). The hack list comes from 6.7 and earlier. That doesn't change this mapping.
- **`.CHA` files:** the file filter is "Diablo Character Files (*.CHA)", and the header string is `DIABLO CHAR FILE`.
  The readme warns that after restoring you must re-equip an item before moving, or Diablo closes. That's a strong
  hint the trainer wrote a raw in-memory `PlayerStruct` without recalculating derived stats. Our import re-derives everything.
- **`.ITM` files:** the header is `ITM01`, and the readme says users made fake ears "with this Trainer and a hex editor on a .itm file".
  So it's a raw item struct after the header, where ear names sit in the name fields.
- **Layouts now known** from real sample files (FORMAT.md Appendix F): `.ITM` = 32-byte header + a 368-byte item record;
  `.CHA` = 20-byte header + player record bytes 0xC0–0x52B8. Both are implemented and tested (`dvl_legacy_itm_read`, `dvl_legacy_cha_read`).
- **Character spoofer** (readme v5.2: change name/class/level "before you join or create a game") only fools other players,
  so it's left out with the PvP features. "Allow level 1–99" is excluded for the same reason.

## 9. Build order for this phase

This phase sits on top of Phase 2 (the core library) and Phase 3 (the app). Neither exists yet. The parity work slots in as:

1. **Phase 2 additions to the C API:** `hotkeys` read/write, `stash.sv` gold read/write, `pTownWarps`,
   ear name pack/unpack, and the game-block field patcher for the offsets above.
2. **Phase 3 UI additions:** a Gold tab (fill slots, stash gold), Experience → next level, Special Hacks
   (readied spell, 12 hotkeys, ear names), a Hacks panel listing the SAVE / SAVE·U toggles, an INI toggles panel,
   and `DVXCHAR1` / `DVXITEM1` import/export.
3. **Forge presets:** fastest hit recovery, max resist-all, +light, indestructible, +spell levels.
4. **Optional:** the "Unlimited Potions" Lua mod, Add-On slots, raw field patches, and `.CHA`/`ITM01` import
   once you supply a sample of each.
