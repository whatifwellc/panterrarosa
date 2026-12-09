// Shared internals of dvlcore. Not part of the public API.
#pragma once

#include <cstddef>
#include <cstdint>
#include <map>
#include <string>
#include <vector>

#include "dvlcore.h"
#include "items.h"
#include "pack.h"

namespace dvlcore {

void SetError(std::string message);
int Fail(int code, std::string message);
bool IsInitialized();
bool HasGameData();

// ---- engine mode -----------------------------------------------------------------
// The engine keeps the game mode in globals. ModeScope sets them for one operation and
// restores them afterwards.
struct Mode {
	bool hellfire = false;
	bool multiplayer = false;
	bool spawn = false;
};

class ModeScope {
public:
	explicit ModeScope(Mode mode);
	~ModeScope();
	ModeScope(const ModeScope &) = delete;
	ModeScope &operator=(const ModeScope &) = delete;

private:
	bool hellfire_, multiplayer_, spawn_, hellfireSaveGame_;
	uint8_t numberOfLevels_;
};

Mode ModeForKind(int kind, bool hellfire);
// A player in slot 0 of the given class, used as the "owner" when recreating items.
devilution::Player &ScratchPlayer(int heroClass);

// ---- archives --------------------------------------------------------------------
struct FileEntry {
	std::vector<uint8_t> decoded;
	bool modified = false;
	bool removed = false;
};

const char *PasswordFor(int kind, const std::string &fileName);
std::vector<std::string> KnownFileNames();

} // namespace dvlcore

struct dvl_save {
	std::string path;
	int kind = DVL_KIND_SINGLE;
	std::map<std::string, dvlcore::FileEntry> files;
};

namespace dvlcore {

// Writes `save` as a complete archive at `path` (no backup). Used for writes and for simulations.
int WriteArchive(const dvl_save &save, const std::string &path);
// Reads every known file of an archive into `out` (decoded). Returns DVL_OK or an error.
int ReadArchive(const std::string &path, int kind, dvl_save &out);

// ---- item helpers ----------------------------------------------------------------
// Pack <-> ref, matching PackItem/UnPackItem index remapping.
dvl_item_ref RefFromPack(const devilution::ItemPack &pack, bool heroIsHellfire, bool spawn);
devilution::ItemPack PackFromRef(const dvl_item_ref &ref, bool heroIsHellfire, bool spawn);
bool RefsEqual(const dvl_item_ref &a, const dvl_item_ref &b);

// Item record (368/372 bytes, heroitems / game / stash / legacy) -> ref.
// mappingIdsAreDiablo: the record's IDidx uses Diablo numbering (vanilla files, non-Hellfire saves).
dvl_item_ref RefFromRecord(const uint8_t *record, bool mappingIdsAreDiablo);

// Builds a real Item from a ref exactly like UnPackItem does after index remapping.
/** `fresh`, if given, receives the item as generated, before the ref's durability and charges are applied. */
devilution::Item ItemFromRef(const dvl_item_ref &ref, int heroClass, devilution::Item *fresh = nullptr);

// Makes engine records (SaveItem layout) for items, via SaveHeroItems on a scratch archive.
// Returns the 55 records (7 body, 40 inv, 8 belt) for a player holding `body`, `inv`, `belt`.
std::vector<std::vector<uint8_t>> MakeItemRecords(const dvl_hero &hero, bool hellfire, int kind);

std::string ScratchDir();

constexpr size_t DiabloRecordSize = 368;
constexpr size_t HellfireRecordSize = 372;

} // namespace dvlcore
