// Hero access: the `hero` pack, the player block in `game`, `heroitems`, and a simulated game load.
#include <SDL.h>

#include <algorithm>
#include <cstring>
#include <filesystem>
#include <string>

#include "internal.hpp"

#include "DiabloUI/diabloui.h"
#include "game_mode.hpp"
#include "inv.h"
#include "loadsave.h"
#include "menu.h"
#include "pfile.h"
#include "player.h"
#include "spells.h"
#include "utils/paths.h"

using namespace devilution;
using namespace dvlcore;

namespace {

// ---- `game` file layout (docs/FORMAT.md §6, Appendices D/E) --------------------------
struct GameLayout {
	bool hellfire;
	size_t player;    // start of the player block
	size_t blockSize; // 21680 / 21920
	size_t recSize;   // 368 / 372
	size_t body, inv, numInv, grid, belt, townWarps, dungMsgs, dungMsgs2, manaShield, reflections, diabloKill;
};

constexpr size_t GHeaderSize = 43;
// Player-block offsets that are the same in both variants.
constexpr size_t PSpellLevels = 0xC1, PMemSpells = 0x108, PName = 0x140, PClass = 0x160, PStr = 0x164, PBaseStr = 0x168,
                 PMag = 0x16C, PBaseMag = 0x170, PDex = 0x174, PBaseDex = 0x178, PVit = 0x17C, PBaseVit = 0x180,
                 PStatPts = 0x184, PHPBase = 0x190, PMaxHPBase = 0x194, PHitPoints = 0x198, PMaxHP = 0x19C,
                 PManaBase = 0x1A4, PMaxManaBase = 0x1A8, PMana = 0x1AC, PMaxMana = 0x1B0, PLevel = 0x1B8, PExp = 0x1BC,
                 PGold = 0x1CC;

bool GameLayoutFor(const std::vector<uint8_t> &game, GameLayout &out)
{
	if (game.size() < 4)
		return false;
	const std::string_view magic(reinterpret_cast<const char *>(game.data()), 4);
	bool hellfire;
	if (magic == "RETL" || magic == "SHAR")
		hellfire = false;
	else if (magic == "HELF" || magic == "SHLF")
		hellfire = true;
	else
		return false;
	const size_t levels = hellfire ? 25 : 17;
	if (hellfire)
		out = { true, GHeaderSize + levels * 8, 21920, HellfireRecordSize, 0x38C, 0xDB8, 0x47D8, 0x47DC, 0x4804, 0x5568, 0x5569, 0x556B, 0x556C, 0x5570, 0x5580 };
	else
		out = { false, GHeaderSize + levels * 8, 21680, DiabloRecordSize, 0x37C, 0xD8C, 0x470C, 0x4710, 0x4738, 0x5478, 0x5479, 0x547B, 0x547C, 0x5480, 0x5490 };
	return game.size() >= out.player + out.blockSize;
}

template <typename T>
T Rd(const uint8_t *p, size_t off)
{
	T v;
	std::memcpy(&v, p + off, sizeof(T));
	return v;
}
template <typename T>
void Wr(uint8_t *p, size_t off, T v) { std::memcpy(p + off, &v, sizeof(T)); }

const FileEntry *Find(const dvl_save *save, const char *name)
{
	auto it = save->files.find(name);
	return it == save->files.end() || it->second.removed ? nullptr : &it->second;
}

bool IsSpawn(int kind) { return kind == DVL_KIND_SPAWN_SINGLE || kind == DVL_KIND_SPAWN_MULTI; }
bool IsSinglePlayer(int kind) { return kind == DVL_KIND_SINGLE || kind == DVL_KIND_SPAWN_SINGLE; }

int ReadPack(const dvl_save *save, PlayerPack &pk)
{
	const FileEntry *hero = Find(save, "hero");
	if (hero == nullptr)
		return Fail(DVL_ERR_NOT_FOUND, "no 'hero' file");
	if (hero->decoded.size() != sizeof(PlayerPack)) // ReadHero rejects any other size
		return Fail(DVL_ERR_FORMAT, "'hero' is " + std::to_string(hero->decoded.size()) + " bytes, expected 1266");
	std::memcpy(&pk, hero->decoded.data(), sizeof(pk));
	return DVL_OK;
}

// pfile_read_player_from_save: with a valid SP game, the game header decides Hellfire, not the pack.
bool EffectiveHellfire(const dvl_save *save, const PlayerPack &pk)
{
	if (IsSinglePlayer(save->kind)) {
		if (const FileEntry *g = Find(save, "game"); g != nullptr) {
			GameLayout layout;
			if (GameLayoutFor(g->decoded, layout))
				return layout.hellfire;
		}
	}
	return pk.bIsHellfire != 0;
}

void HeroFromPack(const PlayerPack &pk, bool hellfire, bool spawn, dvl_hero &h)
{
	h = {};
	std::memcpy(h.name, pk.pName, DVL_NAME_LEN);
	h.name[DVL_NAME_LEN - 1] = '\0';
	h.hero_class = pk.pClass;
	h.level = pk.pLevel;
	h.stat_points = pk.pStatPts;
	h.base_str = pk.pBaseStr;
	h.base_mag = pk.pBaseMag;
	h.base_dex = pk.pBaseDex;
	h.base_vit = pk.pBaseVit;
	h.experience = pk.pExperience;
	h.gold = pk.pGold;
	h.hp_base_raw = pk.pHPBase;
	h.max_hp_base_raw = pk.pMaxHPBase;
	h.mana_base_raw = pk.pManaBase;
	h.max_mana_base_raw = pk.pMaxManaBase;
	std::memcpy(h.spell_levels, pk.pSplLvl, 37);
	std::memcpy(h.spell_levels + 37, pk.pSplLvl2, 10);
	h.known_spells = pk.pMemSpells;
	for (int i = 0; i < DVL_NUM_BODY; i++)
		h.body[i] = RefFromPack(pk.InvBody[i], hellfire, spawn);
	for (int i = 0; i < DVL_NUM_INV; i++)
		h.inv[i] = i < pk._pNumInv ? RefFromPack(pk.InvList[i], hellfire, spawn) : dvl_item_ref { .idx = -1 };
	for (int i = 0; i < DVL_NUM_BELT; i++)
		h.belt[i] = RefFromPack(pk.SpdList[i], hellfire, spawn);
	std::memcpy(h.inv_grid, pk.InvGrid, DVL_NUM_INV);
	h.num_inv = pk._pNumInv;
	h.town_warps = static_cast<uint8_t>(pk.pTownWarps);
	h.dung_msgs = static_cast<uint8_t>(pk.pDungMsgs);
	h.dung_msgs2 = pk.pDungMsgs2;
	h.mana_shield = pk.pManaShield;
	h.reflections = pk.wReflections;
	h.diablo_kill_level = pk.pDiabloKillLevel;
	h.is_hellfire = hellfire ? 1 : 0;
	h.plr_level = pk.plrlevel;
	h.px = pk.px;
	h.py = pk.py;
}

void HeroFromGame(const uint8_t *p, const GameLayout &g, dvl_hero &h)
{
	h = {};
	std::memcpy(h.name, p + PName, DVL_NAME_LEN);
	h.name[DVL_NAME_LEN - 1] = '\0';
	h.hero_class = p[PClass];
	auto u8stat = [&](size_t off) { return static_cast<uint8_t>(std::clamp(Rd<int32_t>(p, off), 0, 255)); };
	h.base_str = u8stat(PBaseStr);
	h.base_mag = u8stat(PBaseMag);
	h.base_dex = u8stat(PBaseDex);
	h.base_vit = u8stat(PBaseVit);
	h.stat_points = u8stat(PStatPts);
	h.level = p[PLevel];
	h.experience = Rd<uint32_t>(p, PExp);
	h.gold = Rd<int32_t>(p, PGold);
	h.hp_base_raw = Rd<int32_t>(p, PHPBase);
	h.max_hp_base_raw = Rd<int32_t>(p, PMaxHPBase);
	h.mana_base_raw = Rd<int32_t>(p, PManaBase);
	h.max_mana_base_raw = Rd<int32_t>(p, PMaxManaBase);
	std::memcpy(h.spell_levels, p + PSpellLevels, DVL_NUM_SPELL_LEVELS);
	h.known_spells = Rd<uint64_t>(p, PMemSpells);
	const bool diabloIds = !g.hellfire;
	for (int i = 0; i < DVL_NUM_BODY; i++)
		h.body[i] = RefFromRecord(p + g.body + i * g.recSize, diabloIds);
	for (int i = 0; i < DVL_NUM_INV; i++)
		h.inv[i] = RefFromRecord(p + g.inv + i * g.recSize, diabloIds);
	for (int i = 0; i < DVL_NUM_BELT; i++)
		h.belt[i] = RefFromRecord(p + g.belt + i * g.recSize, diabloIds);
	h.num_inv = static_cast<uint8_t>(std::clamp(Rd<int32_t>(p, g.numInv), 0, DVL_NUM_INV));
	std::memcpy(h.inv_grid, p + g.grid, DVL_NUM_INV);
	h.town_warps = p[g.townWarps];
	h.dung_msgs = p[g.dungMsgs];
	h.dung_msgs2 = p[g.dungMsgs2];
	h.mana_shield = p[g.manaShield];
	h.reflections = Rd<uint16_t>(p, g.reflections);
	h.diablo_kill_level = Rd<uint32_t>(p, g.diabloKill);
	h.is_hellfire = g.hellfire ? 1 : 0;
}

dvl_item_ref RefFromItem(const Item &item, bool hellfire, bool spawn)
{
	ItemPack pack;
	PackItem(pack, item, hellfire);
	return RefFromPack(pack, hellfire, spawn);
}

int32_t GoldPiles(const dvl_hero &h)
{
	int32_t gold = 0;
	for (int i = 0; i < h.num_inv && i < DVL_NUM_INV; i++)
		if (h.inv[i].idx == IDI_GOLD)
			gold += h.inv[i].gold_value;
	return gold;
}

std::string SavePrefix(int kind)
{
	switch (kind) {
	case DVL_KIND_MULTI: return "multi_";
	case DVL_KIND_SPAWN_SINGLE: return "spawn_";
	case DVL_KIND_SPAWN_MULTI: return "share_";
	default: return "single_";
	}
}

// Captures SDL log lines while the co-op validator runs (it reports failures with LogDebug).
std::string *g_capture = nullptr;
void CaptureLog(void *, int, SDL_LogPriority, const char *message)
{
	if (g_capture != nullptr && message != nullptr && std::strstr(message, "validation failed") != nullptr)
		*g_capture = message;
}

} // namespace

extern "C" {

int dvl_create_hero(const char *saveDir, int kind, int slot, int heroClass, const char *name, int hellfire)
{
	if (!IsInitialized())
		return Fail(DVL_ERR_STATE, "call dvl_init first");
	if (!HasGameData())
		return Fail(DVL_ERR_STATE, "creating a hero needs the game data (dvl_load_game_data)");
	if (saveDir == nullptr || name == nullptr || name[0] == '\0' || slot < 0 || slot >= MAX_CHARACTERS)
		return Fail(DVL_ERR_ARG, "bad arguments");
	if (kind != DVL_KIND_SINGLE && kind != DVL_KIND_MULTI)
		return Fail(DVL_ERR_ARG, "kind must be single or multi");
	if (heroClass < 0 || heroClass >= static_cast<int>(GetNumPlayerClasses()))
		return Fail(DVL_ERR_ARG, "unknown class");
	std::string dir = saveDir;
	if (dir.back() != '/')
		dir += '/';
	const std::string path = dir + SavePrefix(kind) + std::to_string(slot) + ".sv";
	if (std::filesystem::exists(path))
		return Fail(DVL_ERR_STATE, "refusing to overwrite " + path);

	ModeScope scope(ModeForKind(kind, hellfire != 0));
	_uiheroinfo info {};
	info.saveNumber = static_cast<uint32_t>(slot);
	std::snprintf(info.name, sizeof(info.name), "%s", name);
	info.heroclass = static_cast<HeroClass>(heroClass);
	if (Players.size() < 2)
		Players.resize(2);
	MyPlayer = &Players[0];
	paths::SetPrefPath(dir);
	const bool ok = pfile_ui_save_create(&info);
	paths::SetPrefPath(ScratchDir());
	if (!ok || !std::filesystem::exists(path))
		return Fail(DVL_ERR_IO, "the game's hero creation failed for " + path);
	return DVL_OK;
}

int dvl_hero_get(const dvl_save *save, int source, dvl_hero *out)
{
	if (save == nullptr || out == nullptr)
		return Fail(DVL_ERR_ARG, "bad arguments");
	if (source == DVL_FROM_GAME) {
		const FileEntry *g = Find(save, "game");
		GameLayout layout;
		if (!IsSinglePlayer(save->kind) || g == nullptr || !GameLayoutFor(g->decoded, layout))
			return Fail(DVL_ERR_NOT_FOUND, "no single-player game in this save");
		HeroFromGame(g->decoded.data() + layout.player, layout, *out);
		return DVL_OK;
	}
	PlayerPack pk;
	if (int rc = ReadPack(save, pk); rc != DVL_OK)
		return rc;
	HeroFromPack(pk, EffectiveHellfire(save, pk), IsSpawn(save->kind), *out);
	return DVL_OK;
}

int dvl_hero_set(dvl_save *save, const dvl_hero *h)
{
	if (save == nullptr || h == nullptr)
		return Fail(DVL_ERR_ARG, "bad arguments");
	PlayerPack pk;
	if (int rc = ReadPack(save, pk); rc != DVL_OK)
		return rc;
	const bool spawn = IsSpawn(save->kind);
	const bool hellfire = h->is_hellfire != 0;

	// The two copies of the hero as they are now. A value counts as edited only if it differs from BOTH,
	// so whichever copy the caller loaded from, untouched values never overwrite the other copy.
	dvl_hero packWas;
	HeroFromPack(pk, EffectiveHellfire(save, pk), spawn, packWas);
	dvl_hero gameWas {};
	GameLayout g {};
	auto gameIt = save->files.find("game");
	const bool hasGame = IsSinglePlayer(save->kind) && gameIt != save->files.end() && !gameIt->second.removed
	    && GameLayoutFor(gameIt->second.decoded, g);
	if (hasGame)
		HeroFromGame(gameIt->second.decoded.data() + g.player, g, gameWas);

	auto edited = [&](auto now, auto inPack, auto inGame) { return now != inPack && (!hasGame || now != inGame); };
	auto editedBytes = [&](const void *now, const void *inPack, const void *inGame, size_t n) {
		return std::memcmp(now, inPack, n) != 0 && (!hasGame || std::memcmp(now, inGame, n) != 0);
	};
	auto slotRef = [](const dvl_hero &x, int s) -> const dvl_item_ref & {
		return s < 7 ? x.body[s] : s < 47 ? x.inv[s - 7] : x.belt[s - 47];
	};
	static const dvl_item_ref EmptyRef { .idx = -1 };
	auto slotNow = [&](int s) -> const dvl_item_ref & {
		const bool inUse = s < 7 || s >= 47 || (s - 7) < h->num_inv;
		return inUse ? slotRef(*h, s) : EmptyRef;
	};
	const bool modeChanged = packWas.is_hellfire != h->is_hellfire;
	bool slotEdited[55];
	bool anySlotEdited = false;
	for (int s = 0; s < 55; s++) {
		slotEdited[s] = modeChanged
		    || (!RefsEqual(slotNow(s), slotRef(packWas, s)) && (!hasGame || !RefsEqual(slotNow(s), slotRef(gameWas, s))));
		anySlotEdited = anySlotEdited || slotEdited[s];
	}
	const bool nameEdited = std::strncmp(h->name, packWas.name, DVL_NAME_LEN) != 0
	    && (!hasGame || std::strncmp(h->name, gameWas.name, DVL_NAME_LEN) != 0);
	const bool spellsEdited = editedBytes(h->spell_levels, packWas.spell_levels, gameWas.spell_levels, 47)
	    || (hasGame && std::memcmp(h->spell_levels + 47, gameWas.spell_levels + 47, DVL_NUM_SPELL_LEVELS - 47) != 0);
	const bool gridEdited = editedBytes(h->inv_grid, packWas.inv_grid, gameWas.inv_grid, DVL_NUM_INV)
	    || edited(h->num_inv, packWas.num_inv, gameWas.num_inv);

	// ---- 1. hero pack (only the fields UnPackPlayer reads; pTownWarps, pDungMsgs and pManaShield
	//         are never read from or written to the pack by DevilutionX, see docs/FORMAT.md §6).
	if (nameEdited) {
		std::memset(pk.pName, 0, sizeof(pk.pName));
		std::memcpy(pk.pName, h->name, strnlen(h->name, DVL_NAME_LEN - 1));
	}
#define DVL_PACK_FIELD(field, packField) \
	if (edited(h->field, packWas.field, gameWas.field)) pk.packField = h->field
	DVL_PACK_FIELD(hero_class, pClass);
	DVL_PACK_FIELD(level, pLevel);
	DVL_PACK_FIELD(stat_points, pStatPts);
	DVL_PACK_FIELD(base_str, pBaseStr);
	DVL_PACK_FIELD(base_mag, pBaseMag);
	DVL_PACK_FIELD(base_dex, pBaseDex);
	DVL_PACK_FIELD(base_vit, pBaseVit);
	DVL_PACK_FIELD(experience, pExperience);
	DVL_PACK_FIELD(hp_base_raw, pHPBase);
	DVL_PACK_FIELD(max_hp_base_raw, pMaxHPBase);
	DVL_PACK_FIELD(mana_base_raw, pManaBase);
	DVL_PACK_FIELD(max_mana_base_raw, pMaxManaBase);
	DVL_PACK_FIELD(known_spells, pMemSpells);
	DVL_PACK_FIELD(reflections, wReflections);
	DVL_PACK_FIELD(diablo_kill_level, pDiabloKillLevel);
	DVL_PACK_FIELD(plr_level, plrlevel);
	DVL_PACK_FIELD(px, px);
	DVL_PACK_FIELD(py, py);
#undef DVL_PACK_FIELD
	if (h->gold != packWas.gold && (!hasGame || h->gold != gameWas.gold))
		pk.pGold = h->gold;
	else if (anySlotEdited)
		pk.pGold = GoldPiles(*h); // keep the cached total in step with the piles
	if (spellsEdited) {
		std::memcpy(pk.pSplLvl, h->spell_levels, 37);
		std::memcpy(pk.pSplLvl2, h->spell_levels + 37, 10);
	}
	for (int i = 0; i < DVL_NUM_BODY; i++)
		if (slotEdited[i])
			pk.InvBody[i] = PackFromRef(h->body[i], hellfire, spawn);
	for (int i = 0; i < DVL_NUM_INV; i++)
		if (slotEdited[7 + i])
			pk.InvList[i] = i < h->num_inv ? PackFromRef(h->inv[i], hellfire, spawn) : ItemPack {}; // PackPlayer zeroes unused slots
	for (int i = 0; i < DVL_NUM_BELT; i++)
		if (slotEdited[47 + i])
			pk.SpdList[i] = PackFromRef(h->belt[i], hellfire, spawn);
	if (gridEdited) {
		std::memcpy(pk.InvGrid, h->inv_grid, DVL_NUM_INV);
		pk._pNumInv = std::min<uint8_t>(h->num_inv, DVL_NUM_INV);
	}
	if (modeChanged)
		pk.bIsHellfire = hellfire ? 1 : 0;
	FileEntry &heroFile = save->files["hero"];
	std::vector<uint8_t> heroBytes(reinterpret_cast<uint8_t *>(&pk), reinterpret_cast<uint8_t *>(&pk) + sizeof(pk));
	if (heroBytes != heroFile.decoded) {
		heroFile.decoded = std::move(heroBytes);
		heroFile.modified = true;
	}

	// ---- 2. heroitems: engine-made records for edited slots.
	if (auto it = save->files.find("heroitems"); anySlotEdited && it != save->files.end() && !it->second.removed) {
		const std::vector<std::vector<uint8_t>> records = MakeItemRecords(*h, hellfire, save->kind);
		if (records.size() != 55)
			return Fail(DVL_ERR_STATE, "the engine didn't produce item records");
		std::vector<uint8_t> &hi = it->second.decoded;
		const size_t recSize = records[0].size();
		const bool fileHellfire = !hi.empty() && hi[0] != 0;
		if (hi.size() != 1 + 55 * recSize || fileHellfire != hellfire) {
			hi.assign(1, hellfire ? 1 : 0); // rebuild the whole file in the current format
			for (const auto &r : records)
				hi.insert(hi.end(), r.begin(), r.end());
		} else {
			for (int s = 0; s < 55; s++)
				if (slotEdited[s])
					std::copy(records[s].begin(), records[s].end(), hi.begin() + 1 + s * recSize);
		}
		it->second.modified = true;
	}

	// ---- 3. game: patch the player block (single-player with a saved game).
	if (hasGame) {
		std::vector<uint8_t> game = gameIt->second.decoded;
		uint8_t *p = game.data() + g.player;
		auto set32 = [&](size_t off, int32_t now, int32_t inPack, int32_t inGame) { if (edited(now, inPack, inGame)) Wr<int32_t>(p, off, now); };
		auto set8 = [&](size_t off, uint8_t now, uint8_t inPack, uint8_t inGame) { if (edited(now, inPack, inGame)) p[off] = now; };
		if (nameEdited) {
			std::memset(p + PName, 0, DVL_NAME_LEN);
			std::memcpy(p + PName, h->name, strnlen(h->name, DVL_NAME_LEN - 1));
		}
		set8(PClass, h->hero_class, packWas.hero_class, gameWas.hero_class);
		set32(PBaseStr, h->base_str, packWas.base_str, gameWas.base_str);
		set32(PBaseMag, h->base_mag, packWas.base_mag, gameWas.base_mag);
		set32(PBaseDex, h->base_dex, packWas.base_dex, gameWas.base_dex);
		set32(PBaseVit, h->base_vit, packWas.base_vit, gameWas.base_vit);
		set32(PStatPts, h->stat_points, packWas.stat_points, gameWas.stat_points);
		set32(PHPBase, h->hp_base_raw, packWas.hp_base_raw, gameWas.hp_base_raw);
		set32(PMaxHPBase, h->max_hp_base_raw, packWas.max_hp_base_raw, gameWas.max_hp_base_raw);
		set32(PManaBase, h->mana_base_raw, packWas.mana_base_raw, gameWas.mana_base_raw);
		set32(PMaxManaBase, h->max_mana_base_raw, packWas.max_mana_base_raw, gameWas.max_mana_base_raw);
		set8(PLevel, h->level, packWas.level, gameWas.level);
		if (edited(h->experience, packWas.experience, gameWas.experience))
			Wr<uint32_t>(p, PExp, h->experience);
		if (anySlotEdited)
			Wr<int32_t>(p, PGold, GoldPiles(*h)); // LoadGame's player recomputes this from the piles anyway
		if (spellsEdited)
			std::memcpy(p + PSpellLevels, h->spell_levels, DVL_NUM_SPELL_LEVELS);
		if (edited(h->known_spells, packWas.known_spells, gameWas.known_spells))
			Wr<uint64_t>(p, PMemSpells, h->known_spells);
		// Game-only fields. The pack always holds zeros for them (PackPlayer never writes them), so a hero
		// read from the pack doesn't overwrite the game's values unless the caller set them.
		set8(g.townWarps, h->town_warps, packWas.town_warps, gameWas.town_warps);
		set8(g.dungMsgs, h->dung_msgs, packWas.dung_msgs, gameWas.dung_msgs);
		set8(g.dungMsgs2, h->dung_msgs2, packWas.dung_msgs2, gameWas.dung_msgs2);
		set8(g.manaShield, h->mana_shield, packWas.mana_shield, gameWas.mana_shield);
		if (edited(h->reflections, packWas.reflections, gameWas.reflections))
			Wr<uint16_t>(p, g.reflections, h->reflections);
		if (edited(h->diablo_kill_level, packWas.diablo_kill_level, gameWas.diablo_kill_level))
			Wr<uint32_t>(p, g.diabloKill, h->diablo_kill_level);
		if (gridEdited) {
			Wr<int32_t>(p, g.numInv, std::min<int>(h->num_inv, DVL_NUM_INV));
			std::memcpy(p + g.grid, h->inv_grid, DVL_NUM_INV);
		}
		if (anySlotEdited) {
			const std::vector<std::vector<uint8_t>> records = MakeItemRecords(*h, g.hellfire, save->kind);
			if (records.size() != 55 || records[0].size() != g.recSize)
				return Fail(DVL_ERR_STATE, "the engine didn't produce item records for the game file");
			for (int s = 0; s < 55; s++) {
				if (!slotEdited[s])
					continue;
				const size_t off = s < 7 ? g.body + s * g.recSize : s < 47 ? g.inv + (s - 7) * g.recSize : g.belt + (s - 47) * g.recSize;
				std::memcpy(p + off, records[s].data(), g.recSize);
			}
		}

		// Derived values: CalcPlrInv recomputes them on load; write the engine's numbers so the block stays coherent.
		if (game != gameIt->second.decoded) {
			gameIt->second.decoded.swap(game); // simulate with the new block in place
			gameIt->second.modified = true;
			dvl_hero loaded;
			dvl_hero_derived d;
			if (dvl_hero_simulate_load(save, &loaded, &d) == DVL_OK) {
				uint8_t *q = gameIt->second.decoded.data() + g.player;
				Wr<int32_t>(q, PStr, d.str);
				Wr<int32_t>(q, PMag, d.mag);
				Wr<int32_t>(q, PDex, d.dex);
				Wr<int32_t>(q, PVit, d.vit);
				Wr<int32_t>(q, PHitPoints, d.life_raw);
				Wr<int32_t>(q, PMaxHP, d.max_life_raw);
				Wr<int32_t>(q, PMana, d.mana_raw);
				Wr<int32_t>(q, PMaxMana, d.max_mana_raw);
			}
		}
	}
	return DVL_OK;
}

int dvl_hero_simulate_load(const dvl_save *save, dvl_hero *loaded, dvl_hero_derived *derived)
{
	if (save == nullptr || loaded == nullptr || derived == nullptr)
		return Fail(DVL_ERR_ARG, "bad arguments");
	PlayerPack pk;
	if (int rc = ReadPack(save, pk); rc != DVL_OK)
		return rc; // pfile_read_player_from_save would app_fatal on this; never let it get there
	const bool hellfire = EffectiveHellfire(save, pk);
	const bool spawn = IsSpawn(save->kind);

	// Stage a copy under the engine's pref path with save number 0.
	const std::string simDir = ScratchDir() + "sim/";
	std::error_code ec;
	std::filesystem::remove_all(simDir, ec);
	std::filesystem::create_directories(simDir, ec);
	const std::string simPath = simDir + SavePrefix(save->kind) + "0.sv";
	if (int rc = WriteArchive(*save, simPath); rc != DVL_OK)
		return rc;

	ModeScope scope(ModeForKind(save->kind, hellfire));
	paths::SetPrefPath(simDir);
	gSaveNumber = 0;
	if (Players.size() < 2)
		Players.resize(2);
	MyPlayer = &Players[0];
	Player &player = Players[0];
	pfile_read_player_from_save(0, player); // UnPackPlayer + LoadHeroItems + RemoveAllInvalidItems + CalcPlrInv
	paths::SetPrefPath(ScratchDir());

	// The in-game ValidatePlayer() clamps (player.cpp), applied the same way.
	if (player._pExperience > player.getNextExperienceThreshold())
		player._pExperience = player.getNextExperienceThreshold();
	const int maxGold = GOLD_MAX_LIMIT * (gbIsHellfire ? 2 : 1);
	for (int i = 0; i < player._pNumInv; i++)
		if (player.InvList[i]._itype == ItemType::Gold)
			player.InvList[i]._ivalue = std::min(player.InvList[i]._ivalue, maxGold);
	player._pGold = CalculateGold(player);
	uint64_t mask = 0;
	for (auto s = static_cast<size_t>(SpellID::Firebolt); s < SpellsData.size(); s++) {
		if (GetSpellBookLevel(static_cast<SpellID>(s)) != -1) {
			mask |= GetSpellBitmask(static_cast<SpellID>(s));
			player._pSplLvl[s] = std::min(player._pSplLvl[s], MaxSpellLevel);
		}
	}
	player._pMemSpells &= mask;

	// Back to a dvl_hero.
	*loaded = {};
	std::memcpy(loaded->name, player._pName, DVL_NAME_LEN);
	loaded->name[DVL_NAME_LEN - 1] = '\0';
	loaded->hero_class = static_cast<uint8_t>(player._pClass);
	loaded->level = player.getCharacterLevel();
	// The character panel cuts unspent points to what the stats can still absorb (charpanel.cpp).
	loaded->stat_points = static_cast<uint8_t>(std::clamp(std::min(CalcStatDiff(player), player._pStatPts), 0, 255));
	loaded->base_str = static_cast<uint8_t>(player._pBaseStr);
	loaded->base_mag = static_cast<uint8_t>(player._pBaseMag);
	loaded->base_dex = static_cast<uint8_t>(player._pBaseDex);
	loaded->base_vit = static_cast<uint8_t>(player._pBaseVit);
	loaded->experience = player._pExperience;
	loaded->gold = player._pGold;
	loaded->hp_base_raw = player._pHPBase.raw();
	loaded->max_hp_base_raw = player._pMaxHPBase.raw();
	loaded->mana_base_raw = player._pManaBase.raw();
	loaded->max_mana_base_raw = player._pMaxManaBase.raw();
	std::memcpy(loaded->spell_levels, player._pSplLvl, std::min<size_t>(sizeof(player._pSplLvl), DVL_NUM_SPELL_LEVELS));
	loaded->known_spells = player._pMemSpells;
	for (int i = 0; i < DVL_NUM_BODY; i++)
		loaded->body[i] = RefFromItem(player.InvBody[i], hellfire, spawn);
	for (int i = 0; i < DVL_NUM_INV; i++)
		loaded->inv[i] = i < player._pNumInv ? RefFromItem(player.InvList[i], hellfire, spawn) : dvl_item_ref { .idx = -1 };
	for (int i = 0; i < DVL_NUM_BELT; i++)
		loaded->belt[i] = RefFromItem(player.SpdList[i], hellfire, spawn);
	std::memcpy(loaded->inv_grid, player.InvGrid, DVL_NUM_INV);
	loaded->num_inv = static_cast<uint8_t>(player._pNumInv);
	loaded->town_warps = player.pTownWarps;
	loaded->dung_msgs = player.pDungMsgs;
	loaded->dung_msgs2 = player.pDungMsgs2;
	loaded->mana_shield = player.pManaShield ? 1 : 0;
	loaded->reflections = player.wReflections;
	loaded->diablo_kill_level = player.pDiabloKillLevel;
	loaded->is_hellfire = hellfire ? 1 : 0;

	*derived = {};
	derived->str = player._pStrength;
	derived->mag = player._pMagic;
	derived->dex = player._pDexterity;
	derived->vit = player._pVitality;
	derived->life_raw = player._pHitPoints.raw();
	derived->max_life_raw = player._pMaxHP.raw();
	derived->mana_raw = player._pMana.raw();
	derived->max_mana_raw = player._pMaxMana.raw();
	// The character panel's numbers (panels/charpanel.cpp): armor adds 2 per level, damage adds the
	// strength/dexterity modifier (halved with a bow unless a Rogue) and the bonus-damage percentage.
	derived->armor = player.GetArmor() + player.getCharacterLevel() * 2;
	derived->to_hit = player.InvBody[INVLOC_HAND_LEFT]._itype == ItemType::Bow ? player.GetRangedToHit() : player.GetMeleeToHit();
	{
		int damageMod = player._pIBonusDamMod;
		if (player.InvBody[INVLOC_HAND_LEFT]._itype == ItemType::Bow && player._pClass != HeroClass::Rogue)
			damageMod += player._pDamageMod / 2;
		else
			damageMod += player._pDamageMod;
		derived->min_dam = player._pIMinDam + (player._pIBonusDam * player._pIMinDam / 100) + damageMod;
		derived->max_dam = player._pIMaxDam + (player._pIBonusDam * player._pIMaxDam / 100) + damageMod;
	}
	derived->resist_fire = player._pFireResist;
	derived->resist_light = player._pLghtResist;
	derived->resist_magic = player._pMagResist;
	derived->gold = player._pGold;

	// Co-op join: a peer rebuilds us from the network pack and runs UnPackNetPlayer's checks.
	// They measure belt items with the cursor sprites, which come from DIABDAT.MPQ.
	if (!HasGameData()) {
		derived->mp_join_ok = -1;
		std::snprintf(derived->mp_join_problem, sizeof(derived->mp_join_problem), "not checked: load the game data (DIABDAT.MPQ) first");
	} else {
		ModeScope mp(Mode { .hellfire = hellfire, .multiplayer = true, .spawn = spawn });
		PlayerNetPack net {};
		PackNetPlayer(net, player);
		std::string problem;
		g_capture = &problem;
		SDL_LogOutputFunction oldFn;
		void *oldData;
		SDL_LogGetOutputFunction(&oldFn, &oldData);
		const SDL_LogPriority oldPriority = SDL_LogGetPriority(SDL_LOG_CATEGORY_APPLICATION);
		SDL_LogSetOutputFunction(CaptureLog, nullptr);
		SDL_LogSetAllPriority(SDL_LOG_PRIORITY_DEBUG);
		Players[1] = {};
		const bool ok = UnPackNetPlayer(net, Players[1]);
		SDL_LogSetAllPriority(oldPriority);
		SDL_LogSetOutputFunction(oldFn, oldData);
		g_capture = nullptr;
		MyPlayer = &Players[0];
		derived->mp_join_ok = ok ? 1 : 0;
		std::snprintf(derived->mp_join_problem, sizeof(derived->mp_join_problem), "%s", ok ? "" : (problem.empty() ? "rejected by UnPackNetPlayer" : problem.c_str()));
	}
	return DVL_OK;
}

} // extern "C"
