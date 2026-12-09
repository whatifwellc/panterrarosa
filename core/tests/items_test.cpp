// Item regeneration, forge search, ears, and the legacy .ITM / .CHA readers.
#include <algorithm>
#include <climits>
#include <cstring>

#include "test_util.hpp"

using namespace testutil;

namespace {
constexpr uint16_t CF_ONLYGOOD = 1 << 6, CF_UPER15 = 1 << 7, CF_UNIQUE = 1 << 9;
constexpr int AffixMisc = 1 << 0; // AffixItemType::Misc (rings, amulets), tables/itemdat.h
} // namespace

TEST(Tables, Loaded)
{
	EXPECT_GT(dvl_base_item_count(), 150);
	EXPECT_GT(dvl_affix_count(0), 50);
	EXPECT_GT(dvl_affix_count(1), 50);
	EXPECT_GT(dvl_unique_count(), 80);
	EXPECT_GE(dvl_class_count(), 3);
	EXPECT_EQ(dvl_max_level(), 50);
	dvl_class_info w;
	ASSERT_EQ(dvl_class_get(0, &w), DVL_OK);
	EXPECT_EQ(w.max_str, 250); // classes/warrior/attributes.tsv
	EXPECT_EQ(w.max_vit, 100);
}

// The 1990s sample files belong to their original authors and aren't in the repository:
// scripts/fetch_legacy_fixtures.sh downloads them from the archive they were published in.
#define REQUIRE_LEGACY_FIXTURES()                                                                       \
	if (!fs::exists(fs::path(DVLCORE_FIXTURES) / "legacy/itm"))                                          \
	GTEST_SKIP() << "legacy trainer files not present (run core/scripts/fetch_legacy_fixtures.sh)"

TEST(Items, LegacyItmFilesRegenerateIdentically)
{
	REQUIRE_LEGACY_FIXTURES();
	const fs::path dir = fs::path(DVLCORE_FIXTURES) / "legacy/itm";
	int total = 0, matched = 0, mpOnly = 0;
	for (const auto &entry : fs::directory_iterator(dir)) {
		const auto bytes = ReadAll(entry.path());
		dvl_item_ref ref;
		char stored[DVL_ITEM_NAME_LEN];
		int matches = 0;
		ASSERT_EQ(dvl_legacy_itm_read(bytes.data(), bytes.size(), &ref, stored, &matches), DVL_OK) << entry.path();
		total++;
		matched += matches != 0;
		mpOnly += matches == 2;
		if (!matches) {
			dvl_item_info info;
			dvl_item_describe(&ref, 0, 0, 0, &info);
			printf("    differs: %-40s stored '%s' vs regenerated '%s' (ci=0x%04x)\n", entry.path().filename().c_str(), stored,
			    info.name, ref.create_info);
		}
	}
	printf("    %d of %d legacy items regenerate to their stored stats (%d of them only in multiplayer mode)\n", matched, total, mpOnly);
	EXPECT_EQ(total, 73);
	EXPECT_GE(matched * 10, total * 9) << "these were published as legit items";
}

TEST(Items, LegacyChaReadsBaseValuesAndItems)
{
	REQUIRE_LEGACY_FIXTURES();
	const auto bytes = ReadAll(fs::path(DVLCORE_FIXTURES) / "legacy/zombie_warrior_l42.CHA");
	dvl_hero h;
	ASSERT_EQ(dvl_legacy_cha_read(bytes.data(), bytes.size(), &h), DVL_OK) << dvl_last_error();
	EXPECT_STREQ(h.name, ")sBs(-ZoMBiE-eX");
	EXPECT_EQ(h.hero_class, 0);
	EXPECT_EQ(h.base_str, 250);
	EXPECT_EQ(h.base_mag, 50);
	EXPECT_EQ(h.base_dex, 60);
	EXPECT_EQ(h.base_vit, 100);
	EXPECT_EQ(h.level, 42);
	EXPECT_EQ(h.num_inv, 14);
	int bodyItems = 0;
	for (const auto &r : h.body)
		bodyItems += r.idx >= 0;
	EXPECT_GT(bodyItems, 0);
}

TEST(Items, HellfireOnlyBaseIsDroppedInDiabloMode)
{
	int hfOnly = -1;
	for (int i = 0; i < dvl_base_item_count() && hfOnly < 0; i++) {
		dvl_base_item b;
		dvl_base_item_get(i, &b);
		if (b.hellfire_only && b.item_type != 11) // not gold
			hfOnly = i;
	}
	ASSERT_GE(hfOnly, 0);
	dvl_item_ref ref {};
	ref.idx = hfOnly;
	ref.seed = 1;
	dvl_item_info info;
	ASSERT_EQ(dvl_item_describe(&ref, /*hellfire_game=*/0, 0, 0, &info), DVL_OK);
	EXPECT_EQ(info.status, DVL_ITEM_DROPPED_ON_LOAD);
	ASSERT_EQ(dvl_item_describe(&ref, /*hellfire_game=*/1, 0, 0, &info), DVL_OK);
	EXPECT_EQ(info.status, DVL_ITEM_OK);
}

// A new item's ref has no stored durability yet. The fresh values must come from the generator, or a forged
// sword is saved as 0/0 and the game gives it 1 durability (it broke after a few swings).
TEST(Items, FreshDurabilityComesFromTheGeneratorNotTheRef)
{
	dvl_item_ref ref {};
	ref.idx = 1; // Short Sword
	ref.seed = 1;
	dvl_item_info info;
	ASSERT_EQ(dvl_item_describe(&ref, 1, 0, 0, &info), DVL_OK);
	EXPECT_EQ(info.max_durability, 0); // as stored in this ref
	EXPECT_EQ(info.fresh_max_durability, 24);
	ref.max_durability = ref.durability = 24;
	ASSERT_EQ(dvl_item_describe(&ref, 1, 0, 0, &info), DVL_OK);
	EXPECT_EQ(info.durability, 24);
	EXPECT_EQ(info.max_durability, 24);
}

TEST(Items, ForgeFindsRequestedSuffixOnARing)
{
	const int ring = FindBaseItem("Ring");
	ASSERT_GE(ring, 0);
	// A suffix that rings can roll at ilvl 30, chosen from the real table.
	int suffix = -1;
	dvl_affix a {};
	for (int i = 0; i < dvl_affix_count(1) && suffix < 0; i++) {
		dvl_affix_get(1, i, &a);
		// GetItemPower picks affixes with PLMinLvl in [iblvl/2, iblvl]; onlygood => iblvl = ilvl = 30.
		if ((a.item_types & AffixMisc) && a.min_level >= 15 && a.min_level <= 30 && !a.hellfire_only && a.ok_for_good)
			suffix = i;
	}
	ASSERT_GE(suffix, 0);
	const uint16_t ci = 30 | CF_ONLYGOOD;
	ASSERT_TRUE(dvl_create_info_is_legal(ci, 0, ring)) << "ilvl 30 is a legal dungeon drop";

	dvl_forge_target t {};
	t.idx = ring;
	t.create_info = ci;
	t.dw_buff = 0;
	t.prefix = -1;
	t.suffix = suffix;
	t.unique_id = -1;
	t.min_prefix_value = t.min_suffix_value = t.min_armor = t.min_max_dam = INT32_MIN;
	uint32_t seed = 0;
	ASSERT_EQ(dvl_forge_search(&t, 1, 2000000, &seed), 1) << "no seed for ring '" << a.name << "'";

	dvl_item_ref ref {};
	ref.idx = ring;
	ref.create_info = ci;
	ref.seed = seed;
	ref.identified = 1;
	dvl_item_info info;
	ASSERT_EQ(dvl_item_describe(&ref, 0, /*multiplayer=*/1, 0, &info), DVL_OK);
	EXPECT_EQ(info.status, DVL_ITEM_OK) << "legal in co-op";
	EXPECT_EQ(info.suffix_power, a.power);
	EXPECT_NE(std::string(info.name).find(a.name), std::string::npos) << info.name;
	printf("    seed %u -> %s (%s)\n", seed, info.name, info.num_lines > 0 ? info.lines[0] : "");
}

TEST(Items, ForgeFindsASpecificUnique)
{
	// Mirror CheckUnique: the valid uniques for a base at item level L are those with UIMinLvl <= L,
	// and dwBuff's CF_UIDOFFSET picks validUniques[size - 1 - offset].
	// The first unique whose base item can drop (quest uniques can't be rolled).
	dvl_unique u {};
	int uid = -1, base = -1;
	for (int k = 0; k < dvl_unique_count() && base < 0; k++) {
		dvl_unique_get(k, &u);
		for (int i = 0; i < dvl_base_item_count() && base < 0; i++) {
			dvl_base_item b;
			dvl_base_item_get(i, &b);
			if (b.unique_base_id == u.unique_base_id && b.drop_rate > 0 && !b.hellfire_only)
				base = i, uid = k;
		}
	}
	ASSERT_GE(base, 0);
	const int itemLevel = std::max(u.min_level - 4, 1); // CF_UPER15 adds 4 to the bonus level
	const int bonusLevel = itemLevel + 4;
	std::vector<int> valid;
	for (int i = 0; i < dvl_unique_count(); i++) {
		dvl_unique o;
		dvl_unique_get(i, &o);
		if (o.unique_base_id == u.unique_base_id && o.min_level <= bonusLevel)
			valid.push_back(i);
	}
	const int offset = static_cast<int>(valid.size()) - 1 - static_cast<int>(std::find(valid.begin(), valid.end(), uid) - valid.begin());

	dvl_forge_target t {};
	t.idx = base;
	t.create_info = static_cast<uint16_t>(itemLevel | CF_UPER15 | CF_UNIQUE);
	t.dw_buff = static_cast<uint32_t>(offset << 1);
	t.prefix = t.suffix = -1;
	t.unique_id = uid;
	t.min_prefix_value = t.min_suffix_value = t.min_armor = t.min_max_dam = INT32_MIN;
	uint32_t seed = 0;
	ASSERT_EQ(dvl_forge_search(&t, 1, 2000000, &seed), 1) << u.name;
	dvl_item_ref ref {};
	ref.idx = base;
	ref.create_info = t.create_info;
	ref.dw_buff = t.dw_buff;
	ref.seed = seed;
	dvl_item_info info;
	ASSERT_EQ(dvl_item_describe(&ref, 0, 0, 0, &info), DVL_OK);
	EXPECT_EQ(info.unique_id, uid);
	EXPECT_STREQ(info.name, u.name);
	printf("    seed %u -> %s\n", seed, info.name);
}

TEST(Items, EarNameRoundTrip)
{
	dvl_item_ref ear {};
	ear.idx = FindBaseItem("Ear");
	ASSERT_GE(ear.idx, 0);
	ASSERT_EQ(dvl_item_set_ear_name(&ear, "Great_BoBaFeTT"), DVL_OK);
	char name[17];
	ASSERT_EQ(dvl_item_ear_name(&ear, name), DVL_OK);
	EXPECT_STREQ(name, "Great_BoBaFeTT");
	EXPECT_NE(dvl_item_set_ear_name(&ear, "na\xC3\xAFve"), DVL_OK) << "ears are 7-bit ASCII";
}

TEST(Items, InventorySizesComeFromGameData)
{
	if (!dvl_has_game_data())
		GTEST_SKIP() << "needs DIABDAT.MPQ (set DVL_GAME_DATA)";
	const struct { const char *name; int w, h; } expected[] = {
		{ "Potion of Healing", 1, 1 }, { "Ring", 1, 1 }, { "Short Sword", 1, 3 }, { "Two-Handed Sword", 2, 3 }, { "Plate Mail", 2, 3 },
	};
	for (const auto &e : expected) {
		dvl_item_ref ref {};
		ref.idx = FindBaseItem(e.name);
		ASSERT_GE(ref.idx, 0) << e.name;
		int w = 0, h = 0;
		ASSERT_EQ(dvl_item_inv_size(&ref, &w, &h), DVL_OK) << e.name << ": " << dvl_last_error();
		EXPECT_EQ(w, e.w) << e.name;
		EXPECT_EQ(h, e.h) << e.name;
	}
	EXPECT_TRUE(dvl_has_hellfire_data());
}
