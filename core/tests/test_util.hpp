#pragma once

#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

#include <gtest/gtest.h>

#include "dvlcore.h"

namespace testutil {

namespace fs = std::filesystem;

inline std::vector<uint8_t> ReadAll(const fs::path &p)
{
	std::ifstream f(p, std::ios::binary);
	return { std::istreambuf_iterator<char>(f), std::istreambuf_iterator<char>() };
}

// A fresh temp folder per test, removed afterwards.
class TempDir {
public:
	TempDir()
	{
		const auto *info = testing::UnitTest::GetInstance()->current_test_info();
		path_ = fs::temp_directory_path() / "dvlcore-tests" / (std::string(info->test_suite_name()) + "." + info->name());
		fs::remove_all(path_);
		fs::create_directories(path_);
	}
	~TempDir() { fs::remove_all(path_); }
	const fs::path &path() const { return path_; }

private:
	fs::path path_;
};

// The single-player spawn hero shipped with DevilutionX's timedemo test (has hero, heroitems, game, levels).
inline fs::path FixtureSave() { return fs::path(DVL_FIXTURES) / "timedemo/WarriorLevel1to2/spawn_0.sv"; }

// Copies the fixture into dir under the name the game would use, and returns that path.
inline fs::path CopyFixture(const fs::path &dir)
{
	const fs::path dst = dir / "spawn_0.sv";
	fs::copy_file(FixtureSave(), dst, fs::copy_options::overwrite_existing);
	return dst;
}

struct SaveCloser {
	void operator()(dvl_save *s) const { dvl_save_close(s); }
};
using SavePtr = std::unique_ptr<dvl_save, SaveCloser>;

inline SavePtr Open(const fs::path &p, int kind = -1)
{
	SavePtr s(dvl_save_open(p.c_str(), kind));
	EXPECT_NE(s, nullptr) << dvl_last_error();
	return s;
}

inline std::vector<uint8_t> FileOf(const dvl_save *s, const char *name)
{
	const uint8_t *data = nullptr;
	size_t size = 0;
	if (dvl_save_file(s, name, &data, &size) != DVL_OK)
		return {};
	return { data, data + size };
}

inline const char *const KnownNames[] = { "hero", "heroitems", "hotkeys", "game", "levelseeds", "additionalMissiles",
	"perml00", "perml01", "perml02", "perms00" };

inline int FindBaseItem(const char *name)
{
	for (int i = 0; i < dvl_base_item_count(); i++) {
		dvl_base_item b;
		dvl_base_item_get(i, &b);
		if (std::string(b.name) == name)
			return i;
	}
	return -1;
}

} // namespace testutil
