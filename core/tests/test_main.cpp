#include <gtest/gtest.h>

#include "dvlcore.h"
#include "test_util.hpp"

int main(int argc, char **argv)
{
	testing::InitGoogleTest(&argc, argv);
	if (dvl_init(DVL_DEFAULT_ASSETS) != DVL_OK) {
		fprintf(stderr, "dvl_init failed: %s\n", dvl_last_error());
		return 1;
	}
	// Optional: point DVL_GAME_DATA at a folder with your own DIABDAT.MPQ to also run the checks that need it.
	if (const char *gameData = getenv("DVL_GAME_DATA"); gameData != nullptr && dvl_load_game_data(gameData) != DVL_OK)
		fprintf(stderr, "DVL_GAME_DATA set but loading failed: %s\n", dvl_last_error());
	printf("game data (DIABDAT.MPQ): %s\n", dvl_has_game_data() ? "loaded" : "not loaded, co-op join checks are skipped");
	return RUN_ALL_TESTS();
}
