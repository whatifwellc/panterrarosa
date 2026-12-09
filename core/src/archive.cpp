// Save archives: reading, the safe write path, hotkeys and stash gold.
// MPQ I/O and the codec are DevilutionX's own (MpqArchive, MpqWriter, codec_encode/decode).
#include <chrono>
#include <cstring>
#include <ctime>
#include <filesystem>
#include <string>

#include "internal.hpp"

#include "codec.h"
#include "mpq/mpq_reader.hpp"
#include "mpq/mpq_writer.hpp"
#include "pfile.h"
#include "player.h"

using namespace devilution;
namespace fs = std::filesystem;

namespace dvlcore {

std::vector<std::string> KnownFileNames()
{
	std::vector<std::string> names = { "hero", "heroitems", "hotkeys", "game", "levelseeds", "additionalMissiles",
		"spstashitems", "mpstashitems" };
	for (const char *prefix : { "perml", "perms", "templ", "temps" }) {
		for (int i = 0; i < 25; i++) {
			char buf[16];
			std::snprintf(buf, sizeof(buf), "%s%02d", prefix, i);
			names.emplace_back(buf);
		}
	}
	return names;
}

const char *PasswordFor(int kind, const std::string &fileName)
{
	Mode mode = ModeForKind(kind, false);
	if (kind == DVL_KIND_STASH)
		mode.multiplayer = fileName.rfind("mp", 0) == 0; // mpstashitems uses the MP password (SaveStash)
	ModeScope scope(mode);
	return pfile_get_password();
}

int ReadArchive(const std::string &path, int kind, dvl_save &out)
{
	auto archive = MpqArchive::Open(path.c_str());
	if (!archive.has_value())
		return Fail(DVL_ERR_FORMAT, "not a readable MPQ archive: " + path + " (" + archive.error() + ")");
	out.path = path;
	out.kind = kind;
	out.files.clear();
	for (const std::string &name : KnownFileNames()) {
		if (!archive->HasFile(name))
			continue;
		size_t size = 0;
		int32_t error = 0;
		std::unique_ptr<std::byte[]> raw = archive->ReadFile(name, size, error);
		if (error != 0 || raw == nullptr)
			return Fail(DVL_ERR_FORMAT, "can't read '" + name + "' from " + path);
		const size_t decoded = codec_decode(raw.get(), size, PasswordFor(kind, name));
		if (decoded == 0)
			return Fail(DVL_ERR_FORMAT, "'" + name + "' failed the codec checksum (wrong save kind or damaged file)");
		FileEntry entry;
		entry.decoded.assign(reinterpret_cast<uint8_t *>(raw.get()), reinterpret_cast<uint8_t *>(raw.get()) + decoded);
		out.files.emplace(name, std::move(entry));
	}
	return DVL_OK;
}

int WriteArchive(const dvl_save &save, const std::string &path)
{
	std::error_code ec;
	fs::remove(path, ec);
	const bool carryForward = !save.path.empty() && fs::exists(save.path);
	if (carryForward) {
		// MpqWriter rewrites the archive at its own path, so give it a copy of the source, never the original.
		fs::copy_file(save.path, path, fs::copy_options::overwrite_existing, ec);
		if (ec)
			return Fail(DVL_ERR_IO, "can't copy " + save.path + " to staging: " + ec.message());
	}
	{
		MpqWriter writer(path.c_str(), carryForward);
		for (const auto &[name, entry] : save.files) {
			if (entry.removed) {
				writer.RemoveHashEntry(name);
				continue;
			}
			if (carryForward && !entry.modified)
				continue; // carried forward byte-for-byte
			const size_t encodedLen = codec_get_encoded_len(entry.decoded.size());
			std::vector<std::byte> buf(encodedLen);
			std::memcpy(buf.data(), entry.decoded.data(), entry.decoded.size());
			codec_encode(buf.data(), entry.decoded.size(), encodedLen, PasswordFor(save.kind, name));
			if (!writer.WriteFile(name, buf.data(), buf.size()))
				return Fail(DVL_ERR_IO, "can't write '" + name + "' into " + path);
		}
	} // MpqWriter writes the tables when it is destroyed
	return DVL_OK;
}

} // namespace dvlcore

using namespace dvlcore;

namespace {

int KindFromFileName(const std::string &path)
{
	const std::string name = fs::path(path).filename().string();
	if (name.rfind("single_", 0) == 0)
		return DVL_KIND_SINGLE;
	if (name.rfind("multi_", 0) == 0)
		return DVL_KIND_MULTI;
	if (name.rfind("spawn_", 0) == 0)
		return DVL_KIND_SPAWN_SINGLE;
	if (name.rfind("share_", 0) == 0)
		return DVL_KIND_SPAWN_MULTI;
	if (name.rfind("stash", 0) == 0)
		return DVL_KIND_STASH;
	return -1;
}

std::string Timestamp()
{
	const std::time_t now = std::time(nullptr);
	std::tm tm {};
	localtime_r(&now, &tm);
	char buf[32];
	std::strftime(buf, sizeof(buf), "%Y%m%d-%H%M%S", &tm);
	return buf;
}

const FileEntry *Find(const dvl_save *save, const char *name)
{
	if (save == nullptr || name == nullptr)
		return nullptr;
	auto it = save->files.find(name);
	if (it == save->files.end() || it->second.removed)
		return nullptr;
	return &it->second;
}

void Put(dvl_save *save, const std::string &name, std::vector<uint8_t> data)
{
	FileEntry &e = save->files[name];
	if (!e.removed && e.decoded == data)
		return;
	e.decoded = std::move(data);
	e.modified = true;
	e.removed = false;
}

} // namespace

extern "C" {

dvl_save *dvl_save_open(const char *path, int kind)
{
	if (!IsInitialized()) {
		Fail(DVL_ERR_STATE, "call dvl_init first");
		return nullptr;
	}
	if (path == nullptr) {
		Fail(DVL_ERR_ARG, "path is NULL");
		return nullptr;
	}
	if (kind < 0)
		kind = KindFromFileName(path);
	if (kind < 0) {
		Fail(DVL_ERR_ARG, "can't tell the save kind from the file name; pass it explicitly");
		return nullptr;
	}
	auto *save = new dvl_save();
	if (ReadArchive(path, kind, *save) != DVL_OK) {
		delete save;
		return nullptr;
	}
	return save;
}

dvl_save *dvl_save_new(int kind)
{
	if (kind < DVL_KIND_SINGLE || kind > DVL_KIND_STASH) {
		Fail(DVL_ERR_ARG, "unknown save kind");
		return nullptr;
	}
	auto *save = new dvl_save();
	save->kind = kind;
	return save;
}

void dvl_save_close(dvl_save *save) { delete save; }

int dvl_save_get_kind(const dvl_save *save) { return save != nullptr ? save->kind : DVL_ERR_ARG; }

int dvl_save_has_file(const dvl_save *save, const char *name) { return Find(save, name) != nullptr ? 1 : 0; }

int dvl_save_file(const dvl_save *save, const char *name, const uint8_t **data, size_t *size)
{
	const FileEntry *e = Find(save, name);
	if (e == nullptr || data == nullptr || size == nullptr)
		return Fail(DVL_ERR_NOT_FOUND, std::string("no file '") + (name != nullptr ? name : "") + "' in save");
	*data = e->decoded.data();
	*size = e->decoded.size();
	return DVL_OK;
}

int dvl_save_set_file(dvl_save *save, const char *name, const uint8_t *data, size_t size)
{
	if (save == nullptr || name == nullptr || (data == nullptr && size != 0))
		return Fail(DVL_ERR_ARG, "bad arguments");
	bool known = false;
	for (const std::string &n : KnownFileNames())
		known = known || n == name;
	if (!known)
		return Fail(DVL_ERR_ARG, std::string("unknown save file name: ") + name);
	Put(save, name, std::vector<uint8_t>(data, data + size));
	return DVL_OK;
}

int dvl_save_remove_file(dvl_save *save, const char *name)
{
	if (save == nullptr || name == nullptr)
		return Fail(DVL_ERR_ARG, "bad arguments");
	auto it = save->files.find(name);
	if (it == save->files.end())
		return Fail(DVL_ERR_NOT_FOUND, std::string("no file '") + name + "' in save");
	it->second.removed = true;
	it->second.modified = true;
	return DVL_OK;
}

int dvl_save_is_dirty(const dvl_save *save)
{
	if (save == nullptr)
		return 0;
	for (const auto &[name, e] : save->files)
		if (e.modified)
			return 1;
	return 0;
}

int dvl_save_write(dvl_save *save, const char *dest, const char *backupDir, char *backupPath, size_t backupPathLen)
{
	if (save == nullptr || dest == nullptr || backupDir == nullptr)
		return Fail(DVL_ERR_ARG, "save, dest and backup_dir are required");
	if (backupPath != nullptr && backupPathLen > 0)
		backupPath[0] = '\0';
	if (Find(save, "hero") == nullptr && save->kind != DVL_KIND_STASH)
		return Fail(DVL_ERR_STATE, "refusing to write a hero save without a 'hero' file");

	const fs::path destPath = fs::absolute(dest);
	std::error_code ec;
	const fs::path stagingDir = destPath.parent_path() / ".dvledit";
	fs::create_directories(stagingDir, ec);
	if (ec)
		return Fail(DVL_ERR_IO, "can't create " + stagingDir.string() + ": " + ec.message());
	const fs::path staging = stagingDir / destPath.filename();

	// 1. Build the new archive in the staging folder.
	if (int rc = WriteArchive(*save, staging.string()); rc != DVL_OK)
		return rc;

	// 2. Verify: it must re-open and every file must decode to exactly what we meant to write.
	dvl_save check;
	if (int rc = ReadArchive(staging.string(), save->kind, check); rc != DVL_OK) {
		fs::remove(staging, ec);
		return Fail(rc, "verification failed, nothing written: " + std::string(dvl_last_error()));
	}
	for (const auto &[name, e] : save->files) {
		auto it = check.files.find(name);
		const bool present = it != check.files.end();
		if (e.removed ? present : (!present || it->second.decoded != e.decoded)) {
			fs::remove(staging, ec);
			return Fail(DVL_ERR_FORMAT, "verification failed for '" + name + "', nothing written");
		}
	}

	// 3. Back up whatever is at the destination.
	if (fs::exists(destPath)) {
		fs::create_directories(backupDir, ec);
		if (ec)
			return Fail(DVL_ERR_IO, std::string("can't create backup folder ") + backupDir + ": " + ec.message());
		fs::path backup = fs::path(backupDir) / (destPath.filename().string() + "." + Timestamp() + ".bak");
		for (int n = 2; fs::exists(backup); n++)
			backup = fs::path(backupDir) / (destPath.filename().string() + "." + Timestamp() + "-" + std::to_string(n) + ".bak");
		fs::copy_file(destPath, backup, ec);
		if (ec) {
			fs::remove(staging, ec);
			return Fail(DVL_ERR_IO, "backup failed, nothing written: " + ec.message());
		}
		if (backupPath != nullptr && backupPathLen > 0)
			std::snprintf(backupPath, backupPathLen, "%s", backup.c_str());
	}

	// 4. Atomic replace.
	fs::rename(staging, destPath, ec);
	if (ec)
		return Fail(DVL_ERR_IO, "can't move the new save into place: " + ec.message());
	fs::remove(stagingDir, ec); // only succeeds if empty; never leaves clutter in the save folder

	save->path = destPath.string();
	for (auto it = save->files.begin(); it != save->files.end();) {
		if (it->second.removed) {
			it = save->files.erase(it);
		} else {
			it->second.modified = false;
			++it;
		}
	}
	return DVL_OK;
}

// ---------------------------------------------------------------- hotkeys (loadsave.cpp LoadHotkeys/SaveHotkeys)

int dvl_hotkeys_get(const dvl_save *save, dvl_hotkeys *out)
{
	const FileEntry *e = Find(save, "hotkeys");
	if (out == nullptr)
		return Fail(DVL_ERR_ARG, "out is NULL");
	*out = {};
	for (int i = 0; i < DVL_NUM_HOTKEYS; i++) {
		out->spell[i] = -1; // SpellID::Invalid
		out->spell_type[i] = 4; // SpellType::Invalid
	}
	if (e == nullptr)
		return Fail(DVL_ERR_NOT_FOUND, "no hotkeys file");
	const auto &d = e->decoded;
	size_t pos = 0;
	auto rd32 = [&](int32_t &v) { if (pos + 4 <= d.size()) { std::memcpy(&v, &d[pos], 4); } pos += 4; };
	auto rd8 = [&](uint8_t &v) { if (pos < d.size()) { v = d[pos]; } pos += 1; };
	// Old saves: 4 hotkeys without a count byte. LoadHotkeys treats >= HotkeysSize(4) bytes as the new format.
	size_t n = 4;
	const size_t sizeFor4 = 1 + 4 * 4 + 4 + 4 + 1;
	if (d.size() >= sizeFor4)
		n = d[pos++];
	for (size_t i = 0; i < n; i++) {
		int32_t v = -1;
		rd32(v);
		if (i < DVL_NUM_HOTKEYS) out->spell[i] = v;
	}
	for (size_t i = 0; i < n; i++) {
		uint8_t v = 4;
		rd8(v);
		if (i < DVL_NUM_HOTKEYS) out->spell_type[i] = v;
	}
	rd32(out->readied_spell);
	rd8(out->readied_type);
	return DVL_OK;
}

int dvl_hotkeys_set(dvl_save *save, const dvl_hotkeys *hk)
{
	if (save == nullptr || hk == nullptr)
		return Fail(DVL_ERR_ARG, "bad arguments");
	// SaveHotkeys layout: u8 count, i32 spell[12], u8 type[12], i32 readied, u8 readied type.
	std::vector<uint8_t> d;
	d.push_back(DVL_NUM_HOTKEYS);
	auto wr32 = [&](int32_t v) { uint8_t b[4]; std::memcpy(b, &v, 4); d.insert(d.end(), b, b + 4); };
	for (int i = 0; i < DVL_NUM_HOTKEYS; i++) wr32(static_cast<int8_t>(hk->spell[i]));
	for (int i = 0; i < DVL_NUM_HOTKEYS; i++) d.push_back(hk->spell_type[i]);
	wr32(static_cast<int8_t>(hk->readied_spell));
	d.push_back(hk->readied_type);
	Put(save, "hotkeys", std::move(d));
	return DVL_OK;
}

// ---------------------------------------------------------------- stash gold (loadsave.cpp LoadStash/SaveStash)

int dvl_stash_gold_get(const dvl_save *stash, int multiplayer, uint32_t *gold)
{
	if (gold == nullptr)
		return Fail(DVL_ERR_ARG, "gold is NULL");
	*gold = 0;
	const FileEntry *e = Find(stash, multiplayer != 0 ? "mpstashitems" : "spstashitems");
	if (e == nullptr)
		return Fail(DVL_ERR_NOT_FOUND, "no stash data for this mode");
	if (e->decoded.size() < 5 || e->decoded[0] != 0)
		return Fail(DVL_ERR_FORMAT, "unknown stash version");
	std::memcpy(gold, &e->decoded[1], 4);
	return DVL_OK;
}

int dvl_stash_gold_set(dvl_save *stash, int multiplayer, uint32_t gold)
{
	if (stash == nullptr || stash->kind != DVL_KIND_STASH)
		return Fail(DVL_ERR_ARG, "not a stash archive");
	const std::string name = multiplayer != 0 ? "mpstashitems" : "spstashitems";
	std::vector<uint8_t> d;
	if (const FileEntry *e = Find(stash, name.c_str()); e != nullptr) {
		d = e->decoded;
		if (d.size() < 5 || d[0] != 0)
			return Fail(DVL_ERR_FORMAT, "unknown stash version");
	} else {
		// An empty stash, exactly as SaveStash writes it: version, gold, 0 pages, 0 items, current page 0.
		// 17 bytes = IsStashSizeValid(17, 0, 0).
		d.assign(17, 0);
	}
	std::memcpy(&d[1], &gold, 4);
	Put(stash, name, std::move(d));
	return DVL_OK;
}

} // extern "C"
