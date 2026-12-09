// Items: pack/record conversion, regeneration, descriptions, ears, forge search, legacy files.
#include <algorithm>
#include <climits>
#include <cstring>
#include <filesystem>

#include "internal.hpp"

#include "codec.h"
#include "game_mode.hpp"
#include "inv.h"
#include "items/validation.h"
#include "loadsave.h"
#include "mpq/mpq_reader.hpp"
#include "mpq/mpq_writer.hpp"
#include "pfile.h"
#include "player.h"
#include "tables/itemdat.h"

using namespace devilution;

namespace dvlcore {
namespace {

// Offsets inside a 368/372-byte item record (docs/FORMAT.md Appendix C).
constexpr size_t RecSeed = 0, RecCreateInfo = 4, RecType = 8, RecIdentified = 56, RecMagical = 60, RecIName = 125,
                 RecCurs = 192, RecValue = 196, RecCharges = 228, RecMaxCharges = 232, RecDur = 236, RecMaxDur = 240,
                 RecMinDam = 204, RecMaxDam = 208, RecAC = 212, RecMappingId = 360, RecDwBuff = 364;

template <typename T>
T Rd(const uint8_t *p, size_t off)
{
	T v;
	std::memcpy(&v, p + off, sizeof(T));
	return v;
}

uint32_t LoadBE32(const uint8_t *p) { return (uint32_t(p[0]) << 24) | (uint32_t(p[1]) << 16) | (uint32_t(p[2]) << 8) | p[3]; }

void CopyStr(char *dst, size_t n, std::string_view s)
{
	const size_t len = std::min(n - 1, s.size());
	std::memcpy(dst, s.data(), len);
	dst[len] = '\0';
}

bool IsEar(const dvl_item_ref &ref) { return ref.idx == IDI_EAR; }

} // namespace

dvl_item_ref RefFromPack(const ItemPack &pack, bool heroIsHellfire, bool spawn)
{
	dvl_item_ref ref {};
	std::memcpy(ref.raw, &pack, sizeof(pack));
	if (pack.idx == 0xFFFF) {
		ref.idx = -1;
		return ref;
	}
	auto idx = static_cast<_item_indexes>(pack.idx);
	if (spawn)
		idx = RemapItemIdxFromSpawn(idx);
	if (!heroIsHellfire)
		idx = RemapItemIdxFromDiablo(idx);
	ref.idx = idx;
	ref.create_info = pack.iCreateInfo;
	ref.seed = pack.iSeed;
	// UnPackItem ORs CF_HELLFIRE in for Hellfire heroes.
	ref.dw_buff = pack.dwBuff | (heroIsHellfire ? CF_HELLFIRE : 0);
	ref.identified = pack.bId & 1;
	ref.durability = pack.bDur;
	ref.max_durability = pack.bMDur;
	ref.charges = pack.bCh;
	ref.max_charges = pack.bMCh;
	ref.gold_value = pack.wValue;
	return ref;
}

Item ItemFromRef(const dvl_item_ref &ref, int heroClass, Item *fresh)
{
	Item item {};
	if (ref.idx < 0 || ref.idx >= static_cast<int>(AllItemsList.size()))
		return item;
	Player &player = ScratchPlayer(heroClass);
	if (IsEar(ref)) {
		ItemPack pack;
		std::memcpy(&pack, ref.raw, sizeof(pack));
		pack.idx = IDI_EAR; // same number in every numbering
		UnPackItem(pack, player, item, /*isHellfire=*/true);
		return item;
	}
	// Same steps as UnPackItem after its index remapping.
	RecreateItem(player, item, static_cast<_item_indexes>(ref.idx), ref.create_info, ref.seed, ref.gold_value, ref.dw_buff);
	if (fresh != nullptr)
		*fresh = item;
	item._iIdentified = ref.identified != 0;
	item._iMaxDur = ref.max_durability;
	item._iDurability = ClampDurability(item, ref.durability);
	item._iMaxCharges = std::clamp<int>(ref.max_charges, 0, item._iMaxCharges);
	item._iCharges = std::clamp<int>(ref.charges, 0, item._iMaxCharges);
	return item;
}

ItemPack PackFromRef(const dvl_item_ref &ref, bool heroIsHellfire, bool spawn)
{
	ItemPack pack {};
	if (ref.idx < 0) {
		pack.idx = 0xFFFF;
		return pack;
	}
	if (IsEar(ref)) {
		std::memcpy(&pack, ref.raw, sizeof(pack));
		return pack;
	}
	auto idx = static_cast<_item_indexes>(ref.idx);
	if (!heroIsHellfire)
		idx = RemapItemIdxToDiablo(idx);
	if (spawn)
		idx = RemapItemIdxToSpawn(idx);
	pack.idx = static_cast<uint16_t>(idx);
	pack.iSeed = ref.seed;
	pack.iCreateInfo = ref.create_info;
	// PackItem stores (_iMagical << 1) | identified; the loader reads only bit 0.
	const Item item = ItemFromRef(ref, 0);
	pack.bId = static_cast<uint8_t>((item._iMagical << 1) | (ref.identified != 0 ? 1 : 0));
	pack.bMDur = ref.max_durability;
	pack.bDur = std::min(ref.durability, ref.max_durability);
	pack.bCh = ref.charges;
	pack.bMCh = ref.max_charges;
	pack.wValue = ref.idx == IDI_GOLD ? ref.gold_value : 0;
	pack.dwBuff = ref.dw_buff;
	return pack;
}

bool RefsEqual(const dvl_item_ref &a, const dvl_item_ref &b)
{
	if (a.idx < 0 || b.idx < 0)
		return a.idx < 0 && b.idx < 0;
	if (IsEar(a) || IsEar(b))
		return a.idx == b.idx && std::memcmp(a.raw, b.raw, sizeof(a.raw)) == 0;
	return a.idx == b.idx && a.create_info == b.create_info && a.seed == b.seed && a.dw_buff == b.dw_buff
	    && a.identified == b.identified && a.durability == b.durability && a.max_durability == b.max_durability
	    && a.charges == b.charges && a.max_charges == b.max_charges
	    && (a.idx != IDI_GOLD || a.gold_value == b.gold_value);
}

dvl_item_ref RefFromRecord(const uint8_t *rec, bool mappingIdsAreDiablo)
{
	dvl_item_ref ref {};
	ref.idx = -1;
	if (Rd<int32_t>(rec, RecType) == static_cast<int32_t>(ItemType::None))
		return ref;
	int32_t mappingId = Rd<int32_t>(rec, RecMappingId);
	if (mappingIdsAreDiablo && mappingId >= 0 && mappingId < IDI_NUM_DEFAULT_ITEMS)
		mappingId = RemapItemIdxFromDiablo(static_cast<_item_indexes>(mappingId));
	const auto it = ItemMappingIdsToIndices.find(mappingId);
	if (it == ItemMappingIdsToIndices.end())
		return ref; // LoadItemData would reject it too
	ref.idx = it->second;
	ref.seed = Rd<uint32_t>(rec, RecSeed);
	ref.create_info = Rd<uint16_t>(rec, RecCreateInfo);
	ref.dw_buff = Rd<uint32_t>(rec, RecDwBuff);
	ref.identified = Rd<uint32_t>(rec, RecIdentified) != 0 ? 1 : 0;
	ref.durability = static_cast<uint8_t>(std::clamp(Rd<int32_t>(rec, RecDur), 0, 255));
	ref.max_durability = static_cast<uint8_t>(std::clamp(Rd<int32_t>(rec, RecMaxDur), 0, 255));
	ref.charges = static_cast<uint8_t>(std::clamp(Rd<int32_t>(rec, RecCharges), 0, 255));
	ref.max_charges = static_cast<uint8_t>(std::clamp(Rd<int32_t>(rec, RecMaxCharges), 0, 255));
	ref.gold_value = static_cast<uint16_t>(std::clamp(Rd<int32_t>(rec, RecValue), 0, 0xFFFF));
	if (ref.idx == IDI_EAR) {
		// Rebuild the packed ear exactly like PackItem's ear branch does from _iIName/_ivalue/_iCurs.
		const uint8_t *name = rec + RecIName;
		ItemPack pack {};
		pack.idx = IDI_EAR;
		pack.iCreateInfo = static_cast<uint16_t>(name[1] | (name[0] << 8));
		pack.iSeed = LoadBE32(name + 2);
		pack.bId = name[6];
		pack.bDur = name[7];
		pack.bMDur = name[8];
		pack.bCh = name[9];
		pack.bMCh = name[10];
		const int32_t curs = Rd<int32_t>(rec, RecCurs);
		pack.wValue = static_cast<uint16_t>(Rd<int32_t>(rec, RecValue) | (name[11] << 8) | ((curs - ICURS_EAR_SORCERER) << 6));
		pack.dwBuff = LoadBE32(name + 12);
		std::memcpy(ref.raw, &pack, sizeof(pack));
	}
	return ref;
}

std::vector<std::vector<uint8_t>> MakeItemRecords(const dvl_hero &hero, bool hellfire, int kind)
{
	ModeScope scope(ModeForKind(kind, hellfire));
	Player player {};
	player._pClass = static_cast<HeroClass>(hero.hero_class);
	for (int i = 0; i < DVL_NUM_BODY; i++)
		player.InvBody[i] = ItemFromRef(hero.body[i], hero.hero_class);
	for (int i = 0; i < DVL_NUM_INV; i++)
		player.InvList[i] = ItemFromRef(hero.inv[i], hero.hero_class);
	for (int i = 0; i < DVL_NUM_BELT; i++)
		player.SpdList[i] = ItemFromRef(hero.belt[i], hero.hero_class);

	const std::string path = ScratchDir() + "records.sv";
	std::error_code ec;
	std::filesystem::remove(path, ec);
	{
		MpqWriter writer(path.c_str(), /*carryForward=*/false);
		SaveHeroItems(writer, player); // the engine's own SaveItem layout
	}
	std::vector<std::vector<uint8_t>> records;
	auto archive = MpqArchive::Open(path.c_str());
	if (!archive.has_value())
		return records;
	size_t size = 0;
	int32_t error = 0;
	auto raw = archive->ReadFile("heroitems", size, error);
	if (error != 0 || raw == nullptr)
		return records;
	const size_t decoded = codec_decode(raw.get(), size, pfile_get_password());
	const size_t recSize = hellfire ? HellfireRecordSize : DiabloRecordSize;
	const auto *bytes = reinterpret_cast<const uint8_t *>(raw.get());
	if (decoded != 1 + 55 * recSize)
		return records;
	for (int i = 0; i < 55; i++)
		records.emplace_back(bytes + 1 + i * recSize, bytes + 1 + (i + 1) * recSize);
	return records;
}

} // namespace dvlcore

using namespace dvlcore;

namespace {

void FillInfo(const Item &item, dvl_item_info *out)
{
	CopyStr(out->base_name, sizeof(out->base_name), item._iName);
	CopyStr(out->name, sizeof(out->name), item._iIName);
	out->quality = item._iMagical;
	out->item_type = static_cast<int>(item._itype);
	out->equip_loc = item._iLoc;
	out->item_class = item._iClass;
	out->cursor = item._iCurs;
	out->unique_id = item._iMagical == ITEM_QUALITY_UNIQUE ? item._iUid : -1;
	out->prefix_power = item._iPrePower;
	out->suffix_power = item._iSufPower;
	// SaveItemAffix fills VAdd1 first, then VAdd2.
	const bool hasPrefix = item._iPrePower != IPL_INVALID;
	out->prefix_value = hasPrefix ? item._iVAdd1 : 0;
	out->suffix_value = item._iSufPower != IPL_INVALID ? (hasPrefix ? item._iVAdd2 : item._iVAdd1) : 0;
	out->min_dam = item._iMinDam;
	out->max_dam = item._iMaxDam;
	out->armor = item._iAC;
	out->durability = item._iDurability;
	out->max_durability = item._iMaxDur;
	out->charges = item._iCharges;
	out->max_charges = item._iMaxCharges;
	out->spell = static_cast<int>(item._iSpell);
	out->req_str = item._iMinStr;
	out->req_mag = item._iMinMag;
	out->req_dex = item._iMinDex;
	out->value = item._iIvalue;
	out->item_level = item._iCreateInfo & CF_LEVEL;
	out->flags = static_cast<uint32_t>(item._iFlags);
	out->plus_str = item._iPLStr;
	out->plus_mag = item._iPLMag;
	out->plus_dex = item._iPLDex;
	out->plus_vit = item._iPLVit;
	out->plus_to_hit = item._iPLToHit;
	out->plus_dam_pct = item._iPLDam;
	out->plus_ac_pct = item._iPLAC;
	out->resist_fire = item._iPLFR;
	out->resist_light = item._iPLLR;
	out->resist_magic = item._iPLMR;
	out->plus_life = item._iPLHP.whole();
	out->plus_mana = item._iPLMana.whole();
	out->plus_spell_levels = item._iSplLvlAdd;
	out->plus_light = item._iPLLight;

	auto addLine = [out](std::string_view text) {
		if (out->num_lines < 8 && !text.empty())
			CopyStr(out->lines[out->num_lines++], sizeof(out->lines[0]), text);
	};
	if (item._iMagical == ITEM_QUALITY_UNIQUE && item._iUid >= 0 && item._iUid < static_cast<int>(UniqueItems.size())) {
		for (const ItemPower &power : UniqueItems[item._iUid].powers) {
			if (power.type == IPL_INVALID)
				break;
			addLine(PrintItemPower(power.type, item).str());
		}
	} else {
		if (item._iPrePower != IPL_INVALID)
			addLine(PrintItemPower(item._iPrePower, item).str());
		if (item._iSufPower != IPL_INVALID)
			addLine(PrintItemPower(item._iSufPower, item).str());
	}
}

bool AffixMatches(const Item &item, int target, bool suffix)
{
	const item_effect_type power = suffix ? item._iSufPower : item._iPrePower;
	if (target == -1)
		return true;
	if (target == -2)
		return power == IPL_INVALID;
	const auto &list = suffix ? ItemSuffixes : ItemPrefixes;
	if (target < 0 || target >= static_cast<int>(list.size()))
		return false;
	const PLStruct &affix = list[target];
	// The power type plus the affix name in the generated name identify the affix uniquely.
	return power == affix.power.type && std::string_view(item._iIName).find(affix.PLName) != std::string_view::npos;
}

} // namespace

extern "C" {

int dvl_item_describe(const dvl_item_ref *ref, int hellfireGame, int multiplayer, int heroClass, dvl_item_info *out)
{
	if (ref == nullptr || out == nullptr)
		return Fail(DVL_ERR_ARG, "bad arguments");
	if (!IsInitialized())
		return Fail(DVL_ERR_STATE, "call dvl_init first");
	*out = {};
	out->unique_id = -1;
	out->prefix_power = out->suffix_power = -1;
	if (ref->idx < 0) {
		out->status = DVL_ITEM_EMPTY;
		return DVL_OK;
	}
	ModeScope scope(Mode { .hellfire = hellfireGame != 0, .multiplayer = multiplayer != 0 });
	if (ref->idx >= static_cast<int>(AllItemsList.size()) || !IsItemAvailable(ref->idx)) {
		out->status = DVL_ITEM_DROPPED_ON_LOAD;
		return DVL_OK;
	}
	Item fresh;
	Item item = ItemFromRef(*ref, heroClass, &fresh);
	FillInfo(item, out);
	out->fresh_max_durability = fresh._iMaxDur;
	out->fresh_max_charges = fresh._iMaxCharges;
	Item check = item;
	RemoveInvalidItem(check);
	if (item.isEmpty() || check.isEmpty()) {
		out->status = DVL_ITEM_DROPPED_ON_LOAD;
		return DVL_OK;
	}
	if (multiplayer != 0) {
		Player &owner = ScratchPlayer(heroClass);
		owner.setCharacterLevel(GetMaximumCharacterLevel());
		if (!IsItemValid(owner, item)) {
			out->status = DVL_ITEM_MP_INVALID;
			return DVL_OK;
		}
	}
	out->status = DVL_ITEM_OK;
	return DVL_OK;
}

int dvl_item_ear_name(const dvl_item_ref *ref, char out[17])
{
	if (ref == nullptr || out == nullptr || ref->idx != IDI_EAR)
		return Fail(DVL_ERR_ARG, "not an ear");
	ItemPack p;
	std::memcpy(&p, ref->raw, sizeof(p));
	// UnPackItem's ear branch.
	const uint8_t bytes[16] = {
		static_cast<uint8_t>(p.iCreateInfo >> 8), static_cast<uint8_t>(p.iCreateInfo),
		static_cast<uint8_t>(p.iSeed >> 24), static_cast<uint8_t>(p.iSeed >> 16), static_cast<uint8_t>(p.iSeed >> 8), static_cast<uint8_t>(p.iSeed),
		p.bId, p.bDur, p.bMDur, p.bCh, p.bMCh, static_cast<uint8_t>(p.wValue >> 8),
		static_cast<uint8_t>(p.dwBuff >> 24), static_cast<uint8_t>(p.dwBuff >> 16), static_cast<uint8_t>(p.dwBuff >> 8), static_cast<uint8_t>(p.dwBuff)
	};
	for (int i = 0; i < 16; i++)
		out[i] = static_cast<char>(bytes[i] & 0x7F);
	out[16] = '\0';
	return DVL_OK;
}

int dvl_item_set_ear_name(dvl_item_ref *ref, const char *name)
{
	if (ref == nullptr || name == nullptr || ref->idx != IDI_EAR)
		return Fail(DVL_ERR_ARG, "not an ear");
	uint8_t n[16] {};
	for (size_t i = 0; i < 16 && name[i] != '\0'; i++) {
		if (static_cast<unsigned char>(name[i]) > 0x7F)
			return Fail(DVL_ERR_ARG, "ear names are 7-bit ASCII");
		n[i] = static_cast<uint8_t>(name[i]);
	}
	ItemPack p;
	std::memcpy(&p, ref->raw, sizeof(p));
	p.iCreateInfo = static_cast<uint16_t>(n[1] | (n[0] << 8));
	p.iSeed = (uint32_t(n[2]) << 24) | (uint32_t(n[3]) << 16) | (uint32_t(n[4]) << 8) | n[5];
	p.bId = n[6];
	p.bDur = n[7];
	p.bMDur = n[8];
	p.bCh = n[9];
	p.bMCh = n[10];
	p.wValue = static_cast<uint16_t>((p.wValue & 0x00FF) | (n[11] << 8)); // keep level and ear icon bits
	p.dwBuff = (uint32_t(n[12]) << 24) | (uint32_t(n[13]) << 16) | (uint32_t(n[14]) << 8) | n[15];
	std::memcpy(ref->raw, &p, sizeof(p));
	return DVL_OK;
}

int dvl_create_info_is_legal(uint16_t createInfo, uint32_t dwBuff, int32_t idx)
{
	if (!IsInitialized() || idx < 0 || idx >= static_cast<int>(AllItemsList.size()))
		return 0;
	if (idx == IDI_GOLD || idx == IDI_EAR)
		return 1;
	if (!IsCreationFlagComboValid(createInfo))
		return 0;
	Player &owner = ScratchPlayer(0);
	owner.setCharacterLevel(GetMaximumCharacterLevel());
	if ((createInfo & CF_TOWN) != 0)
		return IsTownItemValid(createInfo, owner) ? 1 : 0;
	if ((createInfo & CF_USEFUL) == CF_UPER15)
		return IsUniqueMonsterItemValid(createInfo, dwBuff) ? 1 : 0;
	return IsDungeonItemValid(createInfo, dwBuff) ? 1 : 0;
}

int dvl_forge_search(const dvl_forge_target *t, uint32_t start, uint32_t count, uint32_t *found)
{
	if (t == nullptr || found == nullptr || t->idx < 0 || t->idx >= static_cast<int>(AllItemsList.size()))
		return Fail(DVL_ERR_ARG, "bad forge target");
	ModeScope scope(Mode { .hellfire = (t->dw_buff & CF_HELLFIRE) != 0 });
	Player &player = ScratchPlayer(0);
	for (uint32_t i = 0; i < count; i++) {
		const uint32_t seed = start + i;
		Item item {};
		RecreateItem(player, item, static_cast<_item_indexes>(t->idx), t->create_info, seed, 0, t->dw_buff);
		// Shop items (CF_TOWN) roll their own base item from the seed: it must be the one requested.
		if (item.isEmpty() || item.IDidx != t->idx)
			continue;
		if (t->unique_id >= 0 && !(item._iMagical == ITEM_QUALITY_UNIQUE && item._iUid == t->unique_id))
			continue;
		if (!AffixMatches(item, t->prefix, false) || !AffixMatches(item, t->suffix, true))
			continue;
		const bool hasPrefix = item._iPrePower != IPL_INVALID;
		const int prefixValue = hasPrefix ? item._iVAdd1 : 0;
		const int suffixValue = hasPrefix ? item._iVAdd2 : item._iVAdd1;
		if (t->min_prefix_value != INT32_MIN && prefixValue < t->min_prefix_value)
			continue;
		if (t->min_suffix_value != INT32_MIN && suffixValue < t->min_suffix_value)
			continue;
		if (t->min_armor != INT32_MIN && item._iAC < t->min_armor)
			continue;
		if (t->min_max_dam != INT32_MIN && item._iMaxDam < t->min_max_dam)
			continue;
		*found = seed;
		return 1;
	}
	return 0;
}

// ---------------------------------------------------------------- legacy trainer files (FORMAT.md Appendix F)

int dvl_legacy_itm_read(const uint8_t *data, size_t size, dvl_item_ref *ref, char storedName[DVL_ITEM_NAME_LEN], int *storedMatches)
{
	if (data == nullptr || ref == nullptr)
		return Fail(DVL_ERR_ARG, "bad arguments");
	if (size != 32 + DiabloRecordSize || std::memcmp(data, "ITM01", 5) != 0)
		return Fail(DVL_ERR_FORMAT, "not an ITM01 file (expected 400 bytes starting with ITM01)");
	const uint8_t *rec = data + 32;
	*ref = RefFromRecord(rec, /*mappingIdsAreDiablo=*/true);
	ref->dw_buff &= ~static_cast<uint32_t>(CF_HELLFIRE); // vanilla Diablo items
	if (storedName != nullptr) {
		std::memcpy(storedName, rec + RecIName, DVL_ITEM_NAME_LEN);
		storedName[DVL_ITEM_NAME_LEN - 1] = '\0';
	}
	if (storedMatches != nullptr) {
		*storedMatches = 0;
		// Shop stock is rolled with mode-dependent filters (PremiumItemOk excludes types in multiplayer),
		// so try single-player first, then multiplayer.
		for (int mode = 1; ref->idx >= 0 && mode <= 2 && *storedMatches == 0; mode++) {
			ModeScope scope(Mode { .hellfire = false, .multiplayer = mode == 2 });
			const Item item = ItemFromRef(*ref, 0);
			// Compare what generation decides. Not the display name: the game shortens it to the base item's
			// short name when it doesn't fit the panel (StringInPanel measures it with the font). Not durability or
			// charges either: repairs and recharges lower their maximums legitimately.
			bool same = rec[RecMagical] == static_cast<uint8_t>(item._iMagical)
			    && Rd<int32_t>(rec, RecMinDam) == item._iMinDam && Rd<int32_t>(rec, RecMaxDam) == item._iMaxDam
			    && Rd<int32_t>(rec, RecAC) == item._iAC
			    && Rd<int32_t>(rec, 216) == static_cast<int32_t>(item._iFlags)
			    && Rd<int32_t>(rec, 224) == static_cast<int32_t>(item._iSpell)
			    && static_cast<int8_t>(rec[332]) == item._iPrePower && static_cast<int8_t>(rec[333]) == item._iSufPower
			    && Rd<int32_t>(rec, 336) == item._iVAdd1 && Rd<int32_t>(rec, 344) == item._iVAdd2
			    && static_cast<int8_t>(rec[352]) == item._iMinStr && rec[353] == item._iMinMag && static_cast<int8_t>(rec[354]) == item._iMinDex;
			const int32_t pl[] = { item._iPLDam, item._iPLToHit, item._iPLAC, item._iPLStr, item._iPLMag, item._iPLDex,
				item._iPLVit, item._iPLFR, item._iPLLR, item._iPLMR, item._iPLMana.raw(), item._iPLHP.raw(), item._iPLDamMod,
				item._iPLGetHit, item._iPLLight };
			for (int k = 0; k < 15; k++)
				same = same && Rd<int32_t>(rec, 244 + 4 * k) == pl[k];
			*storedMatches = same ? mode : 0;
		}
	}
	return DVL_OK;
}

int dvl_legacy_cha_read(const uint8_t *data, size_t size, dvl_hero *out)
{
	constexpr size_t Header = 20, Base = 0xC0, BodyLen = 0x52B8 - 0xC0;
	if (data == nullptr || out == nullptr)
		return Fail(DVL_ERR_ARG, "bad arguments");
	if (size < Header + BodyLen || std::memcmp(data, "DIABLO CHAR FILE", 16) != 0)
		return Fail(DVL_ERR_FORMAT, "not a DIABLO CHAR FILE .CHA (too short or wrong header)");
	const uint8_t *b = data + Header - Base; // b + playerOffset = byte at that player-record offset
	*out = {};
	std::memcpy(out->name, b + 0x140, DVL_NAME_LEN);
	out->name[DVL_NAME_LEN - 1] = '\0';
	out->hero_class = b[0x160];
	auto stat = [&](size_t off) { return static_cast<uint8_t>(std::clamp(Rd<int32_t>(b, off), 0, 255)); };
	out->base_str = stat(0x168);
	out->base_mag = stat(0x170);
	out->base_dex = stat(0x178);
	out->base_vit = stat(0x180);
	out->stat_points = stat(0x184);
	out->hp_base_raw = Rd<int32_t>(b, 0x190);
	out->max_hp_base_raw = Rd<int32_t>(b, 0x194);
	out->mana_base_raw = Rd<int32_t>(b, 0x1A4);
	out->max_mana_base_raw = Rd<int32_t>(b, 0x1A8);
	out->level = b[0x1B8];
	out->experience = Rd<uint32_t>(b, 0x1BC);
	out->gold = Rd<int32_t>(b, 0x1CC);
	std::memcpy(out->spell_levels, b + 0xC1, DVL_NUM_SPELL_LEVELS);
	out->known_spells = Rd<uint64_t>(b, 0x108);
	for (int i = 0; i < DVL_NUM_BODY; i++)
		out->body[i] = RefFromRecord(b + 0x37C + i * DiabloRecordSize, true);
	for (int i = 0; i < DVL_NUM_INV; i++)
		out->inv[i] = RefFromRecord(b + 0xD8C + i * DiabloRecordSize, true);
	for (int i = 0; i < DVL_NUM_BELT; i++)
		out->belt[i] = RefFromRecord(b + 0x4738 + i * DiabloRecordSize, true);
	out->num_inv = static_cast<uint8_t>(std::clamp(Rd<int32_t>(b, 0x470C), 0, DVL_NUM_INV));
	std::memcpy(out->inv_grid, b + 0x4710, DVL_NUM_INV);
	out->is_hellfire = 0;
	auto strip = [](dvl_item_ref &r) { r.dw_buff &= ~static_cast<uint32_t>(CF_HELLFIRE); };
	for (auto &r : out->body) strip(r);
	for (auto &r : out->inv) strip(r);
	for (auto &r : out->belt) strip(r);
	return DVL_OK;
}

} // extern "C"
