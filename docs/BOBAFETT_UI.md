# BoBaFeTT's Trainer v6.8: window layouts (reference only)

Decoded statically from the dialog resources in `BoBaFeTT.exe` (extracted from the user's installer; never run),
plus the user's screenshot of the main window. **Layout and labels only.** The new app does not reuse any of
the trainer's artwork:
- Bitmap #132 is the 451×60 "BoBaFeTT's Ultimate Game Trainer" banner: the author's own art and name.
- Bitmap #129 is a 222×300 photo of a boxed Boba Fett action figure: Lucasfilm/Kenner property.
- Bitmap #154 is a toolbar icon strip.
- Icons 1–10 are the skull window icon.

## Main window ("BoBaFeTT's Trainer", 323×278 dialog units)
- Banner across the top, then an **Instructions** box (which game version is running).
- **Character Backup and Restore:** [Save] "Save character to a .CHA file" · [Restore] "Restore character from a .CHA file"
- **Auto Load Equipments:** [Auto Load] "Automatic load equipments to your character"
- **Character Modification:** [Character] "Change or view character stats." · [Gold] "Change all gold slots to 5000." · [Experience] "Change experience points to next level."
- **Items Modification:** [Item] "Import and Export items"
- **Hacks:** [Built-in Hacks] [Special Hacks]
- [Info] [Updates?] · a row of [Add-On 1…5] · [Help] [Exit] · footer with the author's site

The pattern: grouped boxes, each a button with a one-line description beside it.

## Character Attributes (315×250, 60 controls)
- **Name Change:** Name [edit] · [Blank Name] · [Permanent Name Change]
- **Character Class:** dropdown
- **Character Stats:** columns *Base* and *Now* for Strength, Magic, Dexterity, Vitality; Level; Level Up; Life and Mana (Base / Now)
- **Position:** x, y · Dungeon
- **% of Resist:** Fire, Magic, Lightning
- **Right Hand Weapon Hit Damage:** Minimum, Maximum
- **Spells Level:** "Edit all spells to level: [n]" · Spell [dropdown] · Level [n]
- [OK] [Cancel]

## Items Modification (295×166)
- A **list box** of the character's items (text, not a grid)
- [Save Changes] [Cancel] [Import Item] [Export Item]
- Hint: "Put gold at an empty box before clicking to import an item to that box"

## Special Hacks (360×221)
- Instructions: check a box to activate a code, then make a selection
- [x] Change name of your dropped ear [edit]
- [x] Set current spell when enter game [dropdown]
- [x] Set hot keys to spells before game starts: Function Key 5–8, a dropdown each
- [x] Change your character before game starts: Name, Class, Level (the "spoofer": PvP-only, left out)

## Smaller dialogs
- "Please select your character": four slots + Available Character
- "Enter a number:" (Level Up and similar prompts)
- Custom hack editor: Offset (Hex), Length (Hex), Data (Hex)
- Information / About: copyright 2001 Great_BoBaFeTT, thanks to battle.net friends

## How the new app maps to this
| Original | New app |
|---|---|
| Main window buttons | Sidebar of heroes + tabs: Character, Inventory, Forge, Special, Backups |
| Character Attributes | Character tab, the same groups; "Now" values come from the engine's simulated load (read-only) |
| Items Modification list | A visual inventory, equipment and belt with real item icons, plus Import/Export (`.ITM` too) |
| Special Hacks | Special tab: ear name, readied spell, 12 hotkeys (F5–F8 first) |
| Save / Restore `.CHA` | Backups tab: export/import our hero file and read old `.CHA` files |
| Built-in Hacks | Hacks list limited to save edits (docs/PARITY.md) |
