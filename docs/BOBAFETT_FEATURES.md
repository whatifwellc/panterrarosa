# BoBaFeTT's Diablo Trainer v6.8: Feature Reference

This was pulled from the original installer (bobafett68trainer, InstallShield 5) by static analysis. Nothing was ever run.
Use it as the feature spec for the "Bobafett parity" phase of the Mac editor.

## Provenance
- **Author:** Great_BoBaFeTT (his site www.greatbobafett.com is defunct)
- **Binary:** BoBaFeTT.EXE, an MFC app built with Visual C++ 6. The file version is 6.8.0.0, the About box says "Version 6.5", copyright 2001.
- **Installed files:** BoBaFeTT.exe, readme.txt, "Diablo Codes.txt", gamehelp.hlp, MFC42.DLL, MSVCRT.DLL
- **Claims:** works with all Diablo versions including Hellfire, on Win95/98/NT. Diablo must be running first.
- **How it worked:** it attached to the running Diablo process and read and wrote its memory ("Read Diablo Memory" / "Write Diablo Memory"). It never touched save files.
- **In-file comments:** "A really cool trainer written by Great_BoBaFeTT" · PrivateBuild: "For private eyes only friend. :)" · SpecialBuild: "Why are you looking here dude?"

## Main window tabs
Save · Restore · Gold · Character · Experience · Add-On 1–5 · Info

### Character backup and restore
- Save the character to a `.CHA` file (file magic: `DIABLO CHAR FILE`)
- Restore the character from a `.CHA` file
- "Please select your character" picker showing name, class and level
- "Change your character before game starts"

### Gold and experience
- "Change all gold slots to 5000."
- "Change experience points to next level."

### Character Attributes editor
- Name change: Blank Name, plus a Permanent Name Change option
- Character Class
- Strength, Magic, Dexterity and Vitality, each with **Base** and **Now** values
- Level and Level Up
- Life and Mana (Base and Now)
- Position / Dungeon level
- % Resist: Fire, Magic, Lightning
- Right-hand weapon hit damage: Minimum and Maximum
- Spell levels: pick a spell and set its level

### Items Modification
- Save Changes, Cancel, Import Item, Export Item
- Item export file magic: `ITM01`
- Hint text: "Put gold at an empty box before clicking to import an item to that box"
- Auto Load Equipments: automatically loads equipment onto your character

### Special Hacks (these need extra input)
- Change the name of your dropped ear
- Set the current spell when entering a game
- Set hot keys to spells (F5–F8) before the game starts

### Add-Ons
- Five external add-on slots that launch your own .EXE. They pass the character through `C:\TEMP_BDT.CHA` and read it back ("Add-On returned successfully. Character modified."). This was a plugin system.

### Custom hacks
- Add Hacks… lets you enter a description plus an Offset (Hex), Length (Hex) and Data (Hex). These were raw memory patches.
- Turn On, Turn On All, Turn Off, Turn Off All, Remove, Remove All, Update List. Settings were stored in BoBaFeTT.ini.

## Built-in hack toggles
These are grouped by how much sense they make to rebuild in a DevilutionX editor.

**Good fits for single-player or co-op (save edits or engine options):**
- Get All Spells
- Spell Level 23 on wearing (38 total)
- Max Resist All (127%)
- All items indestructible
- Max light radius
- Unlimited Gold (buy anything from Griswold, Adria or Pepin)
- Unlimited Belt (potions stay after drinking)
- Equip anything anywhere
- Fastest Hit Recovery
- Cast spells with any amount of mana
- Cast spells in town
- God Mode from monsters
- Godly mana (God Mode plus Mana Shield)
- Resurrect with full life and mana
- Always see monster hit points and resistances
- Always have the Rogue's trap sight
- Walk through walls / See through walls
- Get into any level ("Go into Hell or Caves with level 1")
- Shrine protection: no loss from Hidden, Enchanted or Sacred shrines, or from the burning cross
- No life cost for Blood Star or Bone Spirit
- Dupe items
- Set map on when entering a game
- Display the player's dungeon level when they speak
- Play Diablo/Hellfire off the hard drive (no-CD)

**Crash-fix patches for 1990s Battle.net (not needed, since DevilutionX fixed these):**
- Prevent Item Crash from another player, plus 2nd and 3rd item crash types
- Prevent the Msg:1 Error crash, Res crash, spell crashes, leave-level crash, too-many-items crash, and Cyber Smoke's 2nd crash
- Pick up extended-ASCII ears

**Player-vs-player griefing (leave out):**
- Auto Kill (Holy Bolt / Heal Other / Blood Star / everyone on the level)
- Auto Kill God Mode
- God Mode from players
- Invisibility (Ghost mode) and Reveal Invisibility
- Finish the game when you kill a monster
- Join games at levels 1–99
- Attack in town / no talking to townspeople
- Join the game by the fountain
