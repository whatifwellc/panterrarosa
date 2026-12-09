/*
 * dvlcore: C API for editing DevilutionX saves, built on DevilutionX's own code.
 *
 * Every format and item rule comes from vendor/devilutionx (see docs/FORMAT.md).
 * All functions run on the calling thread and use the engine's global state, so they are
 * NOT thread-safe: call them from one thread (the app runs seed searches in separate processes).
 *
 * Conventions: functions that can fail return 0 on success or a negative error code, and write a
 * message to dvl_last_error(). Strings are UTF-8 and NUL-terminated.
 */
#ifndef DVLCORE_H
#define DVLCORE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(DVLCORE_BUILDING)
#define DVL_API __attribute__((visibility("default")))
#else
#define DVL_API
#endif

/* ---------------------------------------------------------------- errors / init */

enum {
	DVL_OK = 0,
	DVL_ERR_ARG = -1,
	DVL_ERR_IO = -2,
	DVL_ERR_FORMAT = -3,   /* not an MPQ, codec checksum mismatch, wrong size... */
	DVL_ERR_STATE = -4,    /* not initialised, or the operation doesn't apply to this save */
	DVL_ERR_NOT_FOUND = -5,
};

DVL_API const char *dvl_last_error(void);

/* Loads DevilutionX's data tables (assets/txtdata). Call once before anything else.
 * assets_dir must contain txtdata/ (vendor/devilutionx/assets/, or the app bundle's copy). NULL = build default. */
DVL_API int dvl_init(const char *assets_dir);

/* Optional: loads the user's own game data (DIABDAT.MPQ, and hellfire.mpq if present) read-only, through the
 * engine's loader, from game_data_dir. Needed for inventory item sizes, item icons and the co-op join check
 * (which measures belt items). Never downloads anything. Returns DVL_ERR_NOT_FOUND if there's no DIABDAT.MPQ there. */
DVL_API int dvl_load_game_data(const char *game_data_dir);
DVL_API int dvl_has_game_data(void);
DVL_API int dvl_has_hellfire_data(void);

/* ---------------------------------------------------------------- constants */

#define DVL_NAME_LEN 32
#define DVL_ITEM_NAME_LEN 64
#define DVL_NUM_BODY 7    /* head, ring L, ring R, amulet, hand L, hand R, chest */
#define DVL_NUM_INV 40
#define DVL_NUM_BELT 8
#define DVL_NUM_SPELL_LEVELS 64
#define DVL_NUM_HOTKEYS 12
#define DVL_ITEMPACK_SIZE 19
#define DVL_PLAYERPACK_SIZE 1266

typedef enum dvl_save_kind {
	DVL_KIND_SINGLE = 0, /* single_N.sv */
	DVL_KIND_MULTI = 1,  /* multi_N.sv */
	DVL_KIND_SPAWN_SINGLE = 2,
	DVL_KIND_SPAWN_MULTI = 3,
	DVL_KIND_STASH = 4, /* stash.sv: holds spstashitems (SP password) and mpstashitems (MP password) */
} dvl_save_kind;

/* ---------------------------------------------------------------- items */

/* What the engine needs to regenerate an item (an ItemPack, decoded).
 * idx is the engine's item index (AllItemsList, Hellfire numbering): the pack's Diablo numbering is
 * remapped on read and back on write. idx = -1 means empty. */
typedef struct dvl_item_ref {
	int32_t idx;
	uint16_t create_info;
	uint32_t seed;
	uint32_t dw_buff;
	uint8_t identified;
	uint8_t durability;
	uint8_t max_durability;
	uint8_t charges;
	uint8_t max_charges;
	uint16_t gold_value; /* gold only */
	uint8_t raw[DVL_ITEMPACK_SIZE]; /* the original packed bytes (needed for ears); filled on read */
} dvl_item_ref;

typedef enum dvl_item_status {
	DVL_ITEM_EMPTY = 0,
	DVL_ITEM_OK = 1,
	DVL_ITEM_DROPPED_ON_LOAD = 2, /* the game would delete it (unavailable base, invalid quest unique...) */
	DVL_ITEM_MP_INVALID = 3,      /* loads, but co-op join rejects it / it's disabled in multiplayer */
} dvl_item_status;

/* An item as the engine regenerates it. */
typedef struct dvl_item_info {
	int32_t status;              /* dvl_item_status */
	char base_name[DVL_ITEM_NAME_LEN];
	char name[DVL_ITEM_NAME_LEN]; /* identified name (_iIName) */
	int32_t quality;             /* 0 normal, 1 magic, 2 unique */
	int32_t item_type;           /* ItemType */
	int32_t equip_loc;           /* item_equip_type */
	int32_t item_class;          /* item_class */
	int32_t cursor;              /* _iCurs: icon index into objcurs */
	int32_t unique_id;           /* -1 if not unique */
	int32_t prefix_power, suffix_power; /* item_effect_type, -1 none */
	int32_t prefix_value, suffix_value; /* the rolled value of each affix */
	int32_t min_dam, max_dam, armor;
	int32_t durability, max_durability, charges, max_charges;
	int32_t spell;
	int32_t req_str, req_mag, req_dex;
	int32_t value;               /* _iIvalue (identified value) */
	int32_t item_level;          /* create_info & 63 */
	uint32_t flags;              /* ItemSpecialEffect */
	int32_t plus_str, plus_mag, plus_dex, plus_vit, plus_to_hit, plus_dam_pct, plus_ac_pct;
	int32_t resist_fire, resist_light, resist_magic, plus_life, plus_mana, plus_spell_levels, plus_light;
	int32_t num_lines;
	char lines[8][96];           /* property text, as the game prints it */
	/* What the item generator gives a freshly found copy (before the ref's stored durability and charges are
	 * applied): use these when creating a new item, whose ref has no stored values yet. */
	int32_t fresh_max_durability, fresh_max_charges;
} dvl_item_info;

/* Regenerates an item with RecreateItem. hellfire_game = what the game runs as (affects availability). */
DVL_API int dvl_item_describe(const dvl_item_ref *ref, int hellfire_game, int multiplayer, int hero_class,
    dvl_item_info *out);

/* Inventory size of an item in grid cells (needs game data). */
DVL_API int dvl_item_inv_size(const dvl_item_ref *ref, int *width, int *height);

/* Item icon (needs game data): the inventory sprite for an item's cursor (dvl_item_info.cursor), drawn with the
 * town palette. dvl_item_icon_size gives the pixel size (28 px per inventory cell); dvl_item_icon_rgba fills
 * width*height*4 bytes of RGBA (premultiplied alpha is not used: alpha is 0 or 255). */
DVL_API int dvl_item_icon_size(int cursor, int *width, int *height);
DVL_API int dvl_item_icon_rgba(int cursor, uint8_t *rgba, size_t capacity);

/* Ear names live in the packed fields (UnPackItem ear branch). Max 16 ASCII chars. */
DVL_API int dvl_item_ear_name(const dvl_item_ref *ref, char out[17]);
DVL_API int dvl_item_set_ear_name(dvl_item_ref *ref, const char *name);

/* ---------------------------------------------------------------- data tables */

typedef struct dvl_base_item {
	int32_t index;
	char name[DVL_ITEM_NAME_LEN];
	char short_name[DVL_ITEM_NAME_LEN];
	int32_t item_type, equip_loc, item_class, cursor, unique_base_id, misc_id, spell;
	int32_t min_monster_level, drop_rate, durability, min_dam, max_dam, min_ac, max_ac;
	int32_t req_str, req_mag, req_dex, value;
	int32_t hellfire_only; /* !IsItemAvailable in Diablo mode */
} dvl_base_item;

typedef struct dvl_affix {
	int32_t index;
	int32_t is_suffix;
	char name[DVL_ITEM_NAME_LEN];
	int32_t power, param1, param2;
	int32_t min_level, item_types; /* AffixItemType bit flags */
	int32_t good_evil, chance, ok_for_good, min_val, max_val;
	int32_t hellfire_only; /* power > IPL_LASTDIABLO */
} dvl_affix;

typedef struct dvl_unique {
	int32_t index;
	char name[DVL_ITEM_NAME_LEN];
	int32_t unique_base_id, min_level, cursor, value, num_powers;
	int32_t power[6], param1[6], param2[6];
} dvl_unique;

typedef struct dvl_class_info {
	char name[DVL_NAME_LEN];
	int32_t base_str, base_mag, base_dex, base_vit;
	int32_t max_str, max_mag, max_dex, max_vit;
} dvl_class_info;

typedef struct dvl_spell_info {
	char name[DVL_NAME_LEN];
	int32_t book_level;  /* -1 = can't be learned from a book */
	int32_t staff_level; /* -1 = not on staves */
} dvl_spell_info;

DVL_API int dvl_base_item_count(void);
DVL_API int dvl_base_item_get(int index, dvl_base_item *out);
DVL_API int dvl_affix_count(int suffix);
DVL_API int dvl_affix_get(int suffix, int index, dvl_affix *out);
DVL_API int dvl_unique_count(void);
DVL_API int dvl_unique_get(int index, dvl_unique *out);
DVL_API int dvl_class_count(void);
DVL_API int dvl_class_get(int hero_class, dvl_class_info *out);
DVL_API int dvl_spell_count(void);
DVL_API int dvl_spell_get(int spell, dvl_spell_info *out);
DVL_API int dvl_max_level(void);
DVL_API uint32_t dvl_exp_for_level(int level); /* experience needed to reach level+1 */
/* Engine formulas: Fixed26.6 raw values (x64). */
DVL_API int32_t dvl_base_life_raw(int hero_class, int level, int base_vit);
DVL_API int32_t dvl_base_mana_raw(int hero_class, int level, int base_mag);

/* ---------------------------------------------------------------- save archives */

typedef struct dvl_save dvl_save;

/* Opens a .sv archive read-only and decodes what it can. The kind comes from the file name; override with kind >= 0. */
DVL_API dvl_save *dvl_save_open(const char *path, int kind);
/* An empty save of the given kind with no source file (for restoring an export into a slot, or a new stash). */
DVL_API dvl_save *dvl_save_new(int kind);
DVL_API void dvl_save_close(dvl_save *save);

DVL_API int dvl_save_get_kind(const dvl_save *save);
DVL_API int dvl_save_has_file(const dvl_save *save, const char *name);
/* Decoded bytes of a file inside the archive (hero, heroitems, hotkeys, game, spstashitems...). */
DVL_API int dvl_save_file(const dvl_save *save, const char *name, const uint8_t **data, size_t *size);
/* Replaces a file's decoded bytes (encoded on write). Changes are kept in memory until dvl_save_write. */
DVL_API int dvl_save_set_file(dvl_save *save, const char *name, const uint8_t *data, size_t size);
DVL_API int dvl_save_remove_file(dvl_save *save, const char *name);
DVL_API int dvl_save_is_dirty(const dvl_save *save);

/* Writes the save safely:
 *   1. builds the new archive at "<dest>.dvledit-tmp" (other files carried forward unchanged),
 *   2. re-opens and verifies it decodes,
 *   3. if dest exists, copies it to backup_dir/<name>.<YYYYMMDD-HHMMSS>.bak (backup_dir is created),
 *   4. atomically renames the new file over dest.
 * dest may differ from the source path (clone into another slot). backup_path receives the backup's path ("" if none). */
DVL_API int dvl_save_write(dvl_save *save, const char *dest, const char *backup_dir, char *backup_path, size_t backup_path_len);

/* ---------------------------------------------------------------- hero */

typedef struct dvl_hero {
	char name[DVL_NAME_LEN];
	uint8_t hero_class;
	uint8_t level;
	uint8_t stat_points;
	uint8_t base_str, base_mag, base_dex, base_vit;
	uint32_t experience;
	int32_t gold; /* informational: the game recomputes it from gold piles */
	int32_t hp_base_raw, max_hp_base_raw, mana_base_raw, max_mana_base_raw; /* Fixed26.6 */
	uint8_t spell_levels[DVL_NUM_SPELL_LEVELS];
	uint64_t known_spells; /* bit (SpellID - 1) */
	dvl_item_ref body[DVL_NUM_BODY];
	dvl_item_ref inv[DVL_NUM_INV];
	dvl_item_ref belt[DVL_NUM_BELT];
	int8_t inv_grid[DVL_NUM_INV];
	uint8_t num_inv;
	uint8_t town_warps;  /* SP: bit0 Catacombs, bit1 Caves, bit2 Hell */
	uint8_t dung_msgs, dung_msgs2;
	uint8_t mana_shield;
	uint16_t reflections;
	uint32_t diablo_kill_level;
	uint8_t is_hellfire;
	uint8_t plr_level, px, py; /* dungeon level and tile (hero pack) */
} dvl_hero;

/* Creates a fresh hero exactly as the game's "New Hero" menu does (pfile_ui_save_create), as
 * <save_dir>/<prefix><slot>.sv. Needs game data (starting items are placed by size). Refuses to overwrite.
 * name: up to 15 characters (the menu's limit). kind: DVL_KIND_SINGLE or DVL_KIND_MULTI. */
DVL_API int dvl_create_hero(const char *save_dir, int kind, int slot, int hero_class, const char *name, int hellfire);

/* Source of a hero: the packed `hero` file, or the player block inside a single-player `game` file. */
typedef enum dvl_hero_source { DVL_FROM_HERO = 0, DVL_FROM_GAME = 1 } dvl_hero_source;

DVL_API int dvl_hero_get(const dvl_save *save, int source, dvl_hero *out);
/* Applies the hero to `hero` and, if present, to the `game` player block and `heroitems`.
 * Unchanged fields keep their original bytes; changed items get records made by the engine. */
DVL_API int dvl_hero_set(dvl_save *save, const dvl_hero *hero);

/* Runs the game's own load path (pfile_read_player_from_save) on the in-memory save, and returns
 * the hero as the game would see it after load: clamps applied, invalid items removed. Also returns
 * derived totals. Used for previews and to report edits the game would reject. */
typedef struct dvl_hero_derived {
	int32_t str, mag, dex, vit;
	int32_t life_raw, max_life_raw, mana_raw, max_mana_raw;
	int32_t armor, to_hit, min_dam, max_dam;
	int32_t resist_fire, resist_light, resist_magic;
	int32_t gold;
	int32_t mp_join_ok;      /* 1 = UnPackNetPlayer's co-op join checks pass, 0 = rejected, -1 = not checked (no game data loaded) */
	char mp_join_problem[128];
} dvl_hero_derived;
DVL_API int dvl_hero_simulate_load(const dvl_save *save, dvl_hero *loaded, dvl_hero_derived *derived);

/* Hotkeys file (DevilutionX-only): 12 spell hotkeys + the readied spell. */
typedef struct dvl_hotkeys {
	int32_t spell[DVL_NUM_HOTKEYS];
	uint8_t spell_type[DVL_NUM_HOTKEYS];
	int32_t readied_spell;
	uint8_t readied_type;
} dvl_hotkeys;
DVL_API int dvl_hotkeys_get(const dvl_save *save, dvl_hotkeys *out);
DVL_API int dvl_hotkeys_set(dvl_save *save, const dvl_hotkeys *hk);

/* Stash gold (stash.sv). multiplayer selects mpstashitems instead of spstashitems. */
DVL_API int dvl_stash_gold_get(const dvl_save *stash, int multiplayer, uint32_t *gold);
DVL_API int dvl_stash_gold_set(dvl_save *stash, int multiplayer, uint32_t gold);

/* ---------------------------------------------------------------- forge (seed search) */

typedef struct dvl_forge_target {
	int32_t idx;           /* base item */
	uint16_t create_info;  /* item level + source flags (must be a legal source, see docs/FORMAT.md §5) */
	uint32_t dw_buff;      /* CF_HELLFIRE, CF_UIDOFFSET */
	int32_t prefix;        /* affix index, -1 any, -2 must have none */
	int32_t suffix;        /* affix index, -1 any, -2 must have none */
	int32_t unique_id;     /* -1 any / not required */
	int32_t min_prefix_value, min_suffix_value; /* INT32_MIN = don't care */
	int32_t min_armor, min_max_dam;
} dvl_forge_target;

/* Tries seeds start, start+1, ... (count of them). Returns 1 and sets *found if one matches, 0 if none. */
DVL_API int dvl_forge_search(const dvl_forge_target *target, uint32_t start, uint32_t count, uint32_t *found);
/* Is this create_info a source the co-op validator accepts (IsItemValid rules)? */
DVL_API int dvl_create_info_is_legal(uint16_t create_info, uint32_t dw_buff, int32_t idx);

/* ---------------------------------------------------------------- legacy trainer files */

/* .ITM (docs/FORMAT.md Appendix F). Fills ref (index remapped from Diablo numbering) and the stored name.
 * stored_matches = 1 if regenerating in single-player gives the stored stats and affixes (a genuine item),
 * 2 if it matches only in multiplayer (shop stock depends on the mode), 0 if neither (hacked or from another version). */
DVL_API int dvl_legacy_itm_read(const uint8_t *data, size_t size, dvl_item_ref *ref, char stored_name[DVL_ITEM_NAME_LEN],
    int *stored_matches);
/* .CHA: base values and items only; derived values are recomputed by the caller via dvl_hero_set. */
DVL_API int dvl_legacy_cha_read(const uint8_t *data, size_t size, dvl_hero *out);

#ifdef __cplusplus
}
#endif

#endif /* DVLCORE_H */
