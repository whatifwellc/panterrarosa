// Hero round-trips and edits through `hero`, `heroitems` and the `game` player block.
#include <cstring>

#include "test_util.hpp"

using namespace testutil;

namespace {

bool SameRef(const dvl_item_ref &a, const dvl_item_ref &b)
{
	if (a.idx < 0 || b.idx < 0)
		return a.idx < 0 && b.idx < 0;
	return a.idx == b.idx && a.seed == b.seed && a.create_info == b.create_info && a.identified == b.identified
	    && a.durability == b.durability && a.max_durability == b.max_durability;
}

int FirstEmptyBelt(const dvl_hero &h)
{
	for (int i = 0; i < DVL_NUM_BELT; i++)
		if (h.belt[i].idx < 0)
			return i;
	return -1;
}

int FirstUsedBelt(const dvl_hero &h)
{
	for (int i = 0; i < DVL_NUM_BELT; i++)
		if (h.belt[i].idx >= 0)
			return i;
	return -1;
}

// The co-op check needs DIABDAT.MPQ (set DVL_GAME_DATA to its folder); without it the result is "not checked".
void ExpectJoin(const dvl_hero_derived &d, bool ok)
{
	if (!dvl_has_game_data()) {
		EXPECT_EQ(d.mp_join_ok, -1);
		return;
	}
	EXPECT_EQ(d.mp_join_ok, ok ? 1 : 0) << d.mp_join_problem;
}

} // namespace

TEST(Hero, GetSetWithoutChangesTouchesNothing)
{
	auto s = Open(FixtureSave());
	const auto hero = FileOf(s.get(), "hero"), items = FileOf(s.get(), "heroitems"), game = FileOf(s.get(), "game");
	dvl_hero h;
	ASSERT_EQ(dvl_hero_get(s.get(), DVL_FROM_HERO, &h), DVL_OK) << dvl_last_error();
	ASSERT_EQ(dvl_hero_set(s.get(), &h), DVL_OK) << dvl_last_error();
	EXPECT_FALSE(dvl_save_is_dirty(s.get()));
	EXPECT_EQ(FileOf(s.get(), "hero"), hero);
	EXPECT_EQ(FileOf(s.get(), "heroitems"), items);
	const auto after = FileOf(s.get(), "game");
	ASSERT_EQ(after.size(), game.size());
	int shown = 0;
	for (size_t i = 0; i < game.size() && shown < 12; i++)
		if (after[i] != game[i])
			ADD_FAILURE() << "game byte 0x" << std::hex << i << " (player block +0x" << (i - 179) << ") " << int(game[i]) << " -> " << int(after[i]) << (shown++, "");
}

TEST(Hero, PackAndGameBlockAgree)
{
	auto s = Open(FixtureSave());
	dvl_hero fromHero, fromGame;
	ASSERT_EQ(dvl_hero_get(s.get(), DVL_FROM_HERO, &fromHero), DVL_OK);
	ASSERT_EQ(dvl_hero_get(s.get(), DVL_FROM_GAME, &fromGame), DVL_OK) << dvl_last_error();
	EXPECT_STREQ(fromHero.name, fromGame.name);
	EXPECT_EQ(fromHero.hero_class, fromGame.hero_class);
	EXPECT_EQ(fromHero.level, fromGame.level);
	EXPECT_EQ(fromHero.experience, fromGame.experience);
	EXPECT_EQ(fromHero.base_str, fromGame.base_str);
	EXPECT_EQ(fromHero.base_vit, fromGame.base_vit);
	EXPECT_EQ(fromHero.max_hp_base_raw, fromGame.max_hp_base_raw);
	EXPECT_EQ(fromHero.num_inv, fromGame.num_inv);
	EXPECT_EQ(std::memcmp(fromHero.inv_grid, fromGame.inv_grid, DVL_NUM_INV), 0);
	for (int i = 0; i < DVL_NUM_BODY; i++)
		EXPECT_TRUE(SameRef(fromHero.body[i], fromGame.body[i])) << "body " << i;
	for (int i = 0; i < fromHero.num_inv; i++)
		EXPECT_TRUE(SameRef(fromHero.inv[i], fromGame.inv[i])) << "inv " << i;
	for (int i = 0; i < DVL_NUM_BELT; i++)
		EXPECT_TRUE(SameRef(fromHero.belt[i], fromGame.belt[i])) << "belt " << i;
}

TEST(Hero, SimulatedLoadMatchesSave)
{
	auto s = Open(FixtureSave());
	dvl_hero h, loaded;
	dvl_hero_derived d;
	ASSERT_EQ(dvl_hero_get(s.get(), DVL_FROM_HERO, &h), DVL_OK);
	ASSERT_EQ(dvl_hero_simulate_load(s.get(), &loaded, &d), DVL_OK) << dvl_last_error();
	EXPECT_STREQ(h.name, loaded.name);
	EXPECT_EQ(h.level, loaded.level);
	for (int i = 0; i < DVL_NUM_BODY; i++)
		EXPECT_TRUE(SameRef(h.body[i], loaded.body[i])) << "body " << i;
	for (int i = 0; i < DVL_NUM_BELT; i++)
		EXPECT_TRUE(SameRef(h.belt[i], loaded.belt[i])) << "belt " << i;
	EXPECT_GE(d.str, h.base_str);
	EXPECT_GT(d.max_life_raw, 0);
	ExpectJoin(d, true);
}

TEST(Hero, LevelAndStatEditSurvivesWriteAndLoad)
{
	TempDir tmp;
	const fs::path path = CopyFixture(tmp.path());
	auto s = Open(path);
	dvl_hero h;
	ASSERT_EQ(dvl_hero_get(s.get(), DVL_FROM_HERO, &h), DVL_OK);
	dvl_class_info cls;
	ASSERT_EQ(dvl_class_get(h.hero_class, &cls), DVL_OK);

	h.level = 20;
	h.experience = dvl_exp_for_level(19);
	h.base_vit = static_cast<uint8_t>(cls.max_vit);
	h.max_hp_base_raw = h.hp_base_raw = dvl_base_life_raw(h.hero_class, h.level, h.base_vit);
	h.max_mana_base_raw = h.mana_base_raw = dvl_base_mana_raw(h.hero_class, h.level, h.base_mag);
	ASSERT_EQ(dvl_hero_set(s.get(), &h), DVL_OK) << dvl_last_error();
	ASSERT_EQ(dvl_save_write(s.get(), path.c_str(), (tmp.path() / "bk").c_str(), nullptr, 0), DVL_OK) << dvl_last_error();

	auto back = Open(path);
	dvl_hero loaded, game;
	dvl_hero_derived d;
	ASSERT_EQ(dvl_hero_simulate_load(back.get(), &loaded, &d), DVL_OK);
	EXPECT_EQ(loaded.level, 20);
	EXPECT_EQ(loaded.base_vit, cls.max_vit);
	EXPECT_EQ(loaded.max_hp_base_raw, h.max_hp_base_raw);
	ExpectJoin(d, true);
	// Load Game reads the game file: it must carry the same edit.
	ASSERT_EQ(dvl_hero_get(back.get(), DVL_FROM_GAME, &game), DVL_OK);
	EXPECT_EQ(game.level, 20);
	EXPECT_EQ(game.base_vit, cls.max_vit);
	EXPECT_EQ(game.max_hp_base_raw, h.max_hp_base_raw);
}

TEST(Hero, IllegalValuesAreClampedOrRejectedLikeTheGame)
{
	auto s = Open(FixtureSave());
	dvl_hero h;
	ASSERT_EQ(dvl_hero_get(s.get(), DVL_FROM_HERO, &h), DVL_OK);
	dvl_class_info cls;
	dvl_class_get(h.hero_class, &cls);
	h.base_str = 255;                               // above the class max: UnPackPlayer clamps
	h.max_hp_base_raw = h.hp_base_raw = 5000 * 64;  // above the formula: co-op join rejects
	ASSERT_EQ(dvl_hero_set(s.get(), &h), DVL_OK);
	dvl_hero loaded;
	dvl_hero_derived d;
	ASSERT_EQ(dvl_hero_simulate_load(s.get(), &loaded, &d), DVL_OK);
	EXPECT_EQ(loaded.base_str, cls.max_str);
	ExpectJoin(d, false);
	printf("    co-op check: %s\n", d.mp_join_problem);
}

TEST(Hero, DuplicatedBeltItemReachesAllThreeCopies)
{
	TempDir tmp;
	const fs::path path = CopyFixture(tmp.path());
	auto s = Open(path);
	dvl_hero h;
	ASSERT_EQ(dvl_hero_get(s.get(), DVL_FROM_HERO, &h), DVL_OK);
	const int from = FirstUsedBelt(h), to = FirstEmptyBelt(h);
	ASSERT_GE(from, 0) << "fixture has no belt item";
	ASSERT_GE(to, 0) << "fixture belt is full";
	h.belt[to] = h.belt[from];
	ASSERT_EQ(dvl_hero_set(s.get(), &h), DVL_OK) << dvl_last_error();
	ASSERT_EQ(dvl_save_write(s.get(), path.c_str(), (tmp.path() / "bk").c_str(), nullptr, 0), DVL_OK) << dvl_last_error();

	auto back = Open(path);
	dvl_hero fromHero, fromGame, loaded;
	dvl_hero_derived d;
	ASSERT_EQ(dvl_hero_get(back.get(), DVL_FROM_HERO, &fromHero), DVL_OK);
	ASSERT_EQ(dvl_hero_get(back.get(), DVL_FROM_GAME, &fromGame), DVL_OK);
	ASSERT_EQ(dvl_hero_simulate_load(back.get(), &loaded, &d), DVL_OK);
	EXPECT_TRUE(SameRef(fromHero.belt[to], h.belt[from]));
	EXPECT_TRUE(SameRef(fromGame.belt[to], h.belt[from])) << "game player block updated";
	EXPECT_TRUE(SameRef(loaded.belt[to], h.belt[from])) << "survives the real load path (heroitems agrees)";
	// The engine regenerates the copy identically.
	dvl_item_info a, b;
	dvl_item_describe(&fromHero.belt[from], 0, 0, h.hero_class, &a);
	dvl_item_describe(&fromHero.belt[to], 0, 0, h.hero_class, &b);
	EXPECT_STREQ(a.name, b.name);
	EXPECT_EQ(b.status, DVL_ITEM_OK);
}
