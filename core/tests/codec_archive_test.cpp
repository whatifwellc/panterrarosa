// Archive + codec round-trips, and the safe write path (staging, verify, backup, atomic replace).
#include "test_util.hpp"

using namespace testutil;

TEST(Archive, OpensDevilutionXFixture)
{
	auto s = Open(FixtureSave());
	ASSERT_NE(s, nullptr);
	EXPECT_EQ(dvl_save_get_kind(s.get()), DVL_KIND_SPAWN_SINGLE);
	EXPECT_EQ(FileOf(s.get(), "hero").size(), static_cast<size_t>(DVL_PLAYERPACK_SIZE));
	EXPECT_TRUE(dvl_save_has_file(s.get(), "game"));
	EXPECT_FALSE(dvl_save_is_dirty(s.get()));
}

TEST(Archive, WrongPasswordIsRejected)
{
	// Opening the spawn save as a regular single-player save must fail the codec checksum.
	EXPECT_EQ(dvl_save_open(FixtureSave().c_str(), DVL_KIND_SINGLE), nullptr);
	EXPECT_NE(std::string(dvl_last_error()).find("checksum"), std::string::npos) << dvl_last_error();
}

// Load, save unchanged, and confirm every file decodes to the same bytes.
TEST(Archive, RoundTripUnchangedIsIdentical)
{
	TempDir tmp;
	const fs::path src = CopyFixture(tmp.path());
	const auto srcBytes = ReadAll(src);
	auto s = Open(src);
	ASSERT_NE(s, nullptr);

	const fs::path dst = tmp.path() / "out" / "spawn_0.sv";
	fs::create_directories(dst.parent_path());
	char backup[1024];
	ASSERT_EQ(dvl_save_write(s.get(), dst.c_str(), (tmp.path() / "backups").c_str(), backup, sizeof(backup)), DVL_OK) << dvl_last_error();
	EXPECT_STREQ(backup, "") << "nothing existed at dest, so there's nothing to back up";

	auto a = Open(src);
	auto b = Open(dst);
	ASSERT_NE(b, nullptr);
	int compared = 0;
	for (const char *name : KnownNames) {
		EXPECT_EQ(dvl_save_has_file(a.get(), name), dvl_save_has_file(b.get(), name)) << name;
		if (!dvl_save_has_file(a.get(), name))
			continue;
		EXPECT_EQ(FileOf(a.get(), name), FileOf(b.get(), name)) << name;
		compared++;
	}
	EXPECT_GE(compared, 4);
	EXPECT_EQ(ReadAll(src), srcBytes) << "the source save must never be modified";
}

TEST(Archive, ModifiedFileIsEncodedAndVerified)
{
	TempDir tmp;
	const fs::path src = CopyFixture(tmp.path());
	auto s = Open(src);
	ASSERT_NE(s, nullptr);
	auto hero = FileOf(s.get(), "hero");
	hero[0x10] = 'Z'; // first letter of the name
	ASSERT_EQ(dvl_save_set_file(s.get(), "hero", hero.data(), hero.size()), DVL_OK);
	EXPECT_TRUE(dvl_save_is_dirty(s.get()));

	char backup[1024];
	ASSERT_EQ(dvl_save_write(s.get(), src.c_str(), (tmp.path() / "backups").c_str(), backup, sizeof(backup)), DVL_OK) << dvl_last_error();
	EXPECT_FALSE(dvl_save_is_dirty(s.get()));

	// The backup is the untouched original, byte for byte.
	ASSERT_STRNE(backup, "");
	EXPECT_EQ(ReadAll(backup), ReadAll(FixtureSave()));
	EXPECT_NE(std::string(backup).find("spawn_0.sv."), std::string::npos);

	auto reopened = Open(src);
	EXPECT_EQ(FileOf(reopened.get(), "hero"), hero);
	auto original = Open(FixtureSave());
	EXPECT_EQ(FileOf(reopened.get(), "game"), FileOf(original.get(), "game")) << "untouched files carried forward";
	EXPECT_FALSE(fs::exists(tmp.path() / ".dvledit" / "spawn_0.sv")) << "staging file cleaned up";
}

TEST(Archive, EveryKindUsesItsOwnPassword)
{
	TempDir tmp;
	auto fixture = Open(FixtureSave());
	const auto hero = FileOf(fixture.get(), "hero");
	const struct { int kind; const char *file; } kinds[] = {
		{ DVL_KIND_SINGLE, "single_3.sv" }, { DVL_KIND_MULTI, "multi_3.sv" },
		{ DVL_KIND_SPAWN_SINGLE, "spawn_3.sv" }, { DVL_KIND_SPAWN_MULTI, "share_3.sv" },
	};
	for (const auto &k : kinds) {
		SavePtr s(dvl_save_new(k.kind));
		ASSERT_EQ(dvl_save_set_file(s.get(), "hero", hero.data(), hero.size()), DVL_OK);
		const fs::path dst = tmp.path() / k.file;
		ASSERT_EQ(dvl_save_write(s.get(), dst.c_str(), (tmp.path() / "bk").c_str(), nullptr, 0), DVL_OK) << k.file << ": " << dvl_last_error();
		auto back = Open(dst); // kind from the file name
		EXPECT_EQ(FileOf(back.get(), "hero"), hero) << k.file;
		for (const auto &other : kinds) // and no other password decodes it
			if (other.kind != k.kind)
				EXPECT_EQ(dvl_save_open(dst.c_str(), other.kind), nullptr) << k.file << " opened as kind " << other.kind;
	}
}

TEST(Archive, StashGoldBothModes)
{
	TempDir tmp;
	SavePtr stash(dvl_save_new(DVL_KIND_STASH));
	ASSERT_EQ(dvl_stash_gold_set(stash.get(), 0, 1000000), DVL_OK);
	ASSERT_EQ(dvl_stash_gold_set(stash.get(), 1, 42), DVL_OK);
	const fs::path dst = tmp.path() / "stash.sv";
	ASSERT_EQ(dvl_save_write(stash.get(), dst.c_str(), (tmp.path() / "bk").c_str(), nullptr, 0), DVL_OK) << dvl_last_error();
	auto back = Open(dst);
	uint32_t sp = 0, mp = 0;
	ASSERT_EQ(dvl_stash_gold_get(back.get(), 0, &sp), DVL_OK);
	ASSERT_EQ(dvl_stash_gold_get(back.get(), 1, &mp), DVL_OK);
	EXPECT_EQ(sp, 1000000u);
	EXPECT_EQ(mp, 42u);
	EXPECT_EQ(FileOf(back.get(), "spstashitems").size(), 17u) << "an empty stash as SaveStash writes it";
}

TEST(Archive, HotkeysRoundTrip)
{
	TempDir tmp;
	const fs::path src = CopyFixture(tmp.path());
	auto s = Open(src);
	dvl_hotkeys hk {};
	for (int i = 0; i < DVL_NUM_HOTKEYS; i++) {
		hk.spell[i] = i + 1;
		hk.spell_type[i] = 1; // SpellType::Spell
	}
	hk.readied_spell = 6;
	hk.readied_type = 1;
	ASSERT_EQ(dvl_hotkeys_set(s.get(), &hk), DVL_OK);
	EXPECT_EQ(FileOf(s.get(), "hotkeys").size(), 1u + 12 * 4 + 12 + 4 + 1) << "SaveHotkeys/HotkeysSize layout";
	ASSERT_EQ(dvl_save_write(s.get(), src.c_str(), (tmp.path() / "bk").c_str(), nullptr, 0), DVL_OK);
	auto back = Open(src);
	dvl_hotkeys got {};
	ASSERT_EQ(dvl_hotkeys_get(back.get(), &got), DVL_OK);
	for (int i = 0; i < DVL_NUM_HOTKEYS; i++)
		EXPECT_EQ(got.spell[i], i + 1);
	EXPECT_EQ(got.readied_spell, 6);
}
