// Engine setup, mode handling and the data-table part of the C API.
#include <algorithm>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <optional>
#include <string>
#include <unistd.h>

#include "internal.hpp"

#include "cursor.h"
#include "engine/assets.hpp"
#include "engine/load_file.hpp"
#include "engine/render/clx_render.hpp"
#include "engine/surface.hpp"
#include "game_mode.hpp"
#include "inv.h"
#include "headless_mode.hpp"
#include "loadsave.h"
#include "pfile.h"
#include "player.h"
#include "spells.h"
#include "tables/itemdat.h"
#include "tables/monstdat.h"
#include "tables/playerdat.hpp"
#include "tables/spelldat.h"
#include "utils/paths.h"

using namespace devilution;

// Compile-time check of the byte layouts documented in docs/FORMAT.md, against the real headers.
static_assert(sizeof(PlayerPack) == DVL_PLAYERPACK_SIZE, "PlayerPack size differs from FORMAT.md");
static_assert(sizeof(ItemPack) == DVL_ITEMPACK_SIZE, "ItemPack size differs from FORMAT.md");
static_assert(NUM_INVLOC == DVL_NUM_BODY && InventoryGridCells == DVL_NUM_INV && MaxBeltItems == DVL_NUM_BELT);
static_assert(PlayerNameLength == DVL_NAME_LEN && NumHotkeys == DVL_NUM_HOTKEYS);

namespace dvlcore {
namespace {
std::string g_lastError;
bool g_initialized = false;
bool g_gameData = false;

void CopyStr(char *dst, size_t n, std::string_view s)
{
	const size_t len = std::min(n - 1, s.size());
	std::memcpy(dst, s.data(), len);
	dst[len] = '\0';
}
} // namespace

void SetError(std::string message) { g_lastError = std::move(message); }
int Fail(int code, std::string message)
{
	SetError(std::move(message));
	return code;
}
bool IsInitialized() { return g_initialized; }
bool HasGameData() { return g_gameData; }

ModeScope::ModeScope(Mode mode)
    : hellfire_(gbIsHellfire)
    , multiplayer_(gbIsMultiplayer)
    , spawn_(gbIsSpawn)
    , hellfireSaveGame_(gbIsHellfireSaveGame)
    , numberOfLevels_(giNumberOfLevels)
{
	gbIsHellfire = mode.hellfire;
	gbIsHellfireSaveGame = mode.hellfire;
	gbIsMultiplayer = mode.multiplayer;
	gbIsSpawn = mode.spawn;
	giNumberOfLevels = mode.hellfire ? 25 : 17;
}

ModeScope::~ModeScope()
{
	gbIsHellfire = hellfire_;
	gbIsMultiplayer = multiplayer_;
	gbIsSpawn = spawn_;
	gbIsHellfireSaveGame = hellfireSaveGame_;
	giNumberOfLevels = numberOfLevels_;
}

Mode ModeForKind(int kind, bool hellfire)
{
	Mode m;
	m.hellfire = hellfire;
	m.multiplayer = kind == DVL_KIND_MULTI || kind == DVL_KIND_SPAWN_MULTI;
	m.spawn = kind == DVL_KIND_SPAWN_SINGLE || kind == DVL_KIND_SPAWN_MULTI;
	return m;
}

Player &ScratchPlayer(int heroClass)
{
	if (Players.size() < 2)
		Players.resize(2);
	MyPlayer = &Players[0];
	Player &p = Players[0];
	p = {};
	p._pClass = static_cast<HeroClass>(std::clamp<int>(heroClass, 0, static_cast<int>(GetNumPlayerClasses()) - 1));
	p.setCharacterLevel(1);
	return p;
}

std::string ScratchDir()
{
	const std::filesystem::path dir = std::filesystem::temp_directory_path() / ("dvlcore-" + std::to_string(getpid()));
	std::error_code ec;
	std::filesystem::create_directories(dir, ec);
	return dir.string() + "/";
}

} // namespace dvlcore

using namespace dvlcore;

extern "C" {

const char *dvl_last_error(void) { return g_lastError.c_str(); }

int dvl_init(const char *assetsDir)
{
	if (g_initialized)
		return DVL_OK;
	std::string dir = assetsDir != nullptr ? assetsDir : DVL_DEFAULT_ASSETS;
	if (!dir.empty() && dir.back() != '/')
		dir += '/';
	if (!std::filesystem::exists(dir + "txtdata/items/itemdat.tsv"))
		return Fail(DVL_ERR_IO, "assets folder has no txtdata/items/itemdat.tsv: " + dir);

	HeadlessMode = true;
	paths::SetAssetsPath(dir);
	// Saves are only ever opened through our own staging folder, never the user's save folder.
	paths::SetPrefPath(ScratchDir());

	LoadSpellData();
	LoadPlayerDataFiles();
	LoadMonsterData();
	LoadItemData();
	ScratchPlayer(0);
	g_initialized = true;
	return DVL_OK;
}

int dvl_load_game_data(const char *gameDataDir)
{
	if (!g_initialized)
		return Fail(DVL_ERR_STATE, "call dvl_init first");
	if (g_gameData)
		return DVL_OK;
	if (gameDataDir == nullptr)
		return Fail(DVL_ERR_ARG, "game_data_dir is NULL");
	std::string dir = gameDataDir;
	if (!dir.empty() && dir.back() != '/')
		dir += '/';
	bool found = false;
	for (const char *name : { "DIABDAT.MPQ", "diabdat.mpq", "Diabdat.mpq", "DIABDAT.mpq" })
		found = found || std::filesystem::exists(dir + name);
	if (!found)
		return Fail(DVL_ERR_NOT_FOUND, "no DIABDAT.MPQ in " + dir);
	// The engine searches its pref path (among others) for MPQs: point it at the user's folder for the load only.
	const bool spawn = gbIsSpawn;
	paths::SetPrefPath(dir);
	LoadCoreArchives();
	LoadGameArchives();
	paths::SetPrefPath(ScratchDir());
	gbIsSpawn = spawn;
	if (!HaveMainData())
		return Fail(DVL_ERR_FORMAT, "DIABDAT.MPQ found but the engine couldn't open it");
	// InitCursor also needs DevilutionX's own sprite-width tables (assets/data/inv), and app_fatals or
	// crashes without them: check first.
	for (const char *required : { "data\\inv\\objcurs-widths.txt", "data\\inv\\objcurs.cel" }) {
		if (!FindAsset(required).ok())
			return Fail(DVL_ERR_NOT_FOUND, std::string("missing asset ") + required + " (DevilutionX's assets folder or DIABDAT.MPQ)");
	}
	InitCursor();
	g_gameData = true;
	return DVL_OK;
}

int dvl_has_game_data(void) { return g_gameData ? 1 : 0; }
int dvl_has_hellfire_data(void) { return g_gameData && HaveHellfire() ? 1 : 0; }

int dvl_item_inv_size(const dvl_item_ref *ref, int *width, int *height)
{
	if (ref == nullptr || width == nullptr || height == nullptr)
		return Fail(DVL_ERR_ARG, "bad arguments");
	if (!g_gameData)
		return Fail(DVL_ERR_STATE, "item sizes need the game data (dvl_load_game_data)");
	if (ref->idx < 0)
		return Fail(DVL_ERR_ARG, "empty item");
	ModeScope scope(Mode { .hellfire = (ref->dw_buff & CF_HELLFIRE) != 0 });
	const Item item = ItemFromRef(*ref, 0);
	const Size size = GetInventorySize(item);
	*width = size.width;
	*height = size.height;
	return DVL_OK;
}

namespace {
std::array<std::array<uint8_t, 3>, 256> g_palette {};
bool g_paletteLoaded = false;

std::optional<ClxSprite> IconSprite(int cursor)
{
	if (!g_gameData) {
		Fail(DVL_ERR_STATE, "item icons need the game data (dvl_load_game_data)");
		return std::nullopt;
	}
	if (cursor < 0) {
		Fail(DVL_ERR_ARG, "bad cursor");
		return std::nullopt;
	}
	return GetInvItemSprite(cursor + static_cast<int>(CURSOR_FIRSTITEM));
}
} // namespace

int dvl_item_icon_size(int cursor, int *width, int *height)
{
	if (width == nullptr || height == nullptr)
		return Fail(DVL_ERR_ARG, "bad arguments");
	const std::optional<ClxSprite> sprite = IconSprite(cursor);
	if (!sprite)
		return g_gameData ? DVL_ERR_ARG : DVL_ERR_STATE;
	*width = sprite->width();
	*height = sprite->height();
	return DVL_OK;
}

int dvl_item_icon_rgba(int cursor, uint8_t *rgba, size_t capacity)
{
	const std::optional<ClxSprite> found = IconSprite(cursor);
	if (!found)
		return g_gameData ? DVL_ERR_ARG : DVL_ERR_STATE;
	const ClxSprite sprite = *found;
	const int w = sprite.width(), h = sprite.height();
	if (rgba == nullptr || capacity < static_cast<size_t>(w) * h * 4)
		return Fail(DVL_ERR_ARG, "buffer too small");
	if (!g_paletteLoaded) {
		LoadFileInMem("levels\\towndata\\town.pal", g_palette);
		g_paletteLoaded = true;
	}
	// Draw twice over different backgrounds: pixels that agree belong to the sprite, the rest are transparent.
	OwnedSurface a(w, h), b(w, h);
	for (int y = 0; y < h; y++) {
		std::memset(a.at(0, y), 0, w);
		std::memset(b.at(0, y), 255, w);
	}
	RenderClxSprite(a, sprite, { 0, 0 });
	RenderClxSprite(b, sprite, { 0, 0 });
	for (int y = 0; y < h; y++) {
		for (int x = 0; x < w; x++) {
			const uint8_t ia = *a.at(x, y), ib = *b.at(x, y);
			uint8_t *px = rgba + (static_cast<size_t>(y) * w + x) * 4;
			if (ia == ib) {
				px[0] = g_palette[ia][0];
				px[1] = g_palette[ia][1];
				px[2] = g_palette[ia][2];
				px[3] = 255;
			} else {
				px[0] = px[1] = px[2] = px[3] = 0;
			}
		}
	}
	return DVL_OK;
}

int dvl_base_item_count(void) { return static_cast<int>(AllItemsList.size()); }

int dvl_base_item_get(int index, dvl_base_item *out)
{
	if (out == nullptr || index < 0 || index >= dvl_base_item_count())
		return Fail(DVL_ERR_ARG, "base item index out of range");
	const ItemData &d = AllItemsList[index];
	*out = {};
	out->index = index;
	CopyStr(out->name, sizeof(out->name), d.iName);
	CopyStr(out->short_name, sizeof(out->short_name), d.iSName);
	out->item_type = static_cast<int>(d.itype);
	out->equip_loc = d.iLoc;
	out->item_class = d.iClass;
	out->cursor = d.iCurs;
	out->unique_base_id = d.iItemId;
	out->misc_id = d.iMiscId;
	out->spell = static_cast<int>(d.iSpell);
	out->min_monster_level = d.iMinMLvl;
	out->drop_rate = d.dropRate;
	out->durability = d.iDurability;
	out->min_dam = d.iMinDam;
	out->max_dam = d.iMaxDam;
	out->min_ac = d.iMinAC;
	out->max_ac = d.iMaxAC;
	out->req_str = d.iMinStr;
	out->req_mag = d.iMinMag;
	out->req_dex = d.iMinDex;
	out->value = d.iValue;
	{
		ModeScope scope(Mode { .hellfire = false });
		out->hellfire_only = IsItemAvailable(index) ? 0 : 1;
	}
	return DVL_OK;
}

int dvl_affix_count(int suffix) { return static_cast<int>((suffix != 0 ? ItemSuffixes : ItemPrefixes).size()); }

int dvl_affix_get(int suffix, int index, dvl_affix *out)
{
	const auto &list = suffix != 0 ? ItemSuffixes : ItemPrefixes;
	if (out == nullptr || index < 0 || index >= static_cast<int>(list.size()))
		return Fail(DVL_ERR_ARG, "affix index out of range");
	const PLStruct &a = list[index];
	*out = {};
	out->index = index;
	out->is_suffix = suffix != 0;
	CopyStr(out->name, sizeof(out->name), a.PLName);
	out->power = a.power.type;
	out->param1 = a.power.param1;
	out->param2 = a.power.param2;
	out->min_level = a.PLMinLvl;
	out->item_types = static_cast<int>(a.PLIType);
	out->good_evil = a.PLGOE;
	out->chance = a.PLChance;
	out->ok_for_good = a.PLOk ? 1 : 0;
	out->min_val = a.minVal;
	out->max_val = a.maxVal;
	out->hellfire_only = a.power.type > IPL_LASTDIABLO ? 1 : 0;
	return DVL_OK;
}

int dvl_unique_count(void) { return static_cast<int>(UniqueItems.size()); }

int dvl_unique_get(int index, dvl_unique *out)
{
	if (out == nullptr || index < 0 || index >= dvl_unique_count())
		return Fail(DVL_ERR_ARG, "unique index out of range");
	const UniqueItem &u = UniqueItems[index];
	*out = {};
	out->index = index;
	CopyStr(out->name, sizeof(out->name), u.UIName);
	out->unique_base_id = u.UIItemId;
	out->min_level = u.UIMinLvl;
	out->cursor = u.UICurs;
	out->value = u.UIValue;
	out->num_powers = u.UINumPL;
	for (int i = 0; i < 6; i++) {
		out->power[i] = u.powers[i].type;
		out->param1[i] = u.powers[i].param1;
		out->param2[i] = u.powers[i].param2;
	}
	return DVL_OK;
}

int dvl_class_count(void) { return static_cast<int>(GetNumPlayerClasses()); }

int dvl_class_get(int heroClass, dvl_class_info *out)
{
	if (out == nullptr || heroClass < 0 || heroClass >= dvl_class_count())
		return Fail(DVL_ERR_ARG, "class out of range");
	const auto cls = static_cast<HeroClass>(heroClass);
	const ClassAttributes &a = GetClassAttributes(cls);
	*out = {};
	CopyStr(out->name, sizeof(out->name), GetPlayerDataForClass(cls).className);
	out->base_str = a.baseStr;
	out->base_mag = a.baseMag;
	out->base_dex = a.baseDex;
	out->base_vit = a.baseVit;
	out->max_str = a.maxStr;
	out->max_mag = a.maxMag;
	out->max_dex = a.maxDex;
	out->max_vit = a.maxVit;
	return DVL_OK;
}

int dvl_spell_count(void) { return static_cast<int>(SpellsData.size()); }

int dvl_spell_get(int spell, dvl_spell_info *out)
{
	if (out == nullptr || spell < 0 || spell >= dvl_spell_count())
		return Fail(DVL_ERR_ARG, "spell out of range");
	*out = {};
	CopyStr(out->name, sizeof(out->name), SpellsData[spell].sNameText);
	out->book_level = GetSpellBookLevel(static_cast<SpellID>(spell));
	out->staff_level = GetSpellStaffLevel(static_cast<SpellID>(spell));
	return DVL_OK;
}

int dvl_max_level(void) { return GetMaximumCharacterLevel(); }

uint32_t dvl_exp_for_level(int level) { return GetNextExperienceThresholdForLevel(static_cast<unsigned>(std::max(level, 0))); }

int32_t dvl_base_life_raw(int heroClass, int level, int baseVit)
{
	Player &p = ScratchPlayer(heroClass);
	p.setCharacterLevel(static_cast<uint8_t>(std::clamp(level, 1, 255)));
	p._pBaseVit = baseVit;
	return p.calculateBaseLife().raw();
}

int32_t dvl_base_mana_raw(int heroClass, int level, int baseMag)
{
	Player &p = ScratchPlayer(heroClass);
	p.setCharacterLevel(static_cast<uint8_t>(std::clamp(level, 1, 255)));
	p._pBaseMag = baseMag;
	return p.calculateBaseMana().raw();
}

} // extern "C"
