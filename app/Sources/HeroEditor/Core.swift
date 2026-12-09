// Swift bridge over the dvlcore C API (core/include/dvlcore.h).
// The core uses the engine's global state, so every call happens on the main actor.
import AppKit
import CDvlCore
import Foundation

struct CoreError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    static func last() -> CoreError { CoreError(message: String(cString: dvl_last_error())) }
}

@discardableResult
func check(_ rc: Int32) throws -> Int32 {
    if rc < 0 { throw CoreError.last() }
    return rc
}

// MARK: - Fixed-size C arrays (imported as tuples)

func tupleArray<T, E>(_ tuple: T, count: Int, of _: E.Type) -> [E] {
    withUnsafeBytes(of: tuple) { Array($0.bindMemory(to: E.self).prefix(count)) }
}

func setTuple<T, E>(_ tuple: inout T, _ values: [E]) {
    withUnsafeMutableBytes(of: &tuple) { raw in
        let buf = raw.bindMemory(to: E.self)
        for i in 0..<min(buf.count, values.count) { buf[i] = values[i] }
    }
}

func tupleString<T>(_ tuple: T) -> String {
    withUnsafeBytes(of: tuple) { raw in
        let bytes = raw.bindMemory(to: UInt8.self)
        let end = bytes.firstIndex(of: 0) ?? bytes.count
        return String(decoding: bytes[..<end], as: UTF8.self)
    }
}

func setTupleString<T>(_ tuple: inout T, _ s: String, capacity: Int) {
    var bytes = Array(s.utf8.prefix(capacity - 1))
    // Don't cut a multi-byte character in half.
    while !bytes.isEmpty, String(bytes: bytes, encoding: .utf8) == nil { bytes.removeLast() }
    withUnsafeMutableBytes(of: &tuple) { raw in
        raw.initializeMemory(as: UInt8.self, repeating: 0)
        raw.copyBytes(from: bytes)
    }
}

// MARK: - Engine

enum SaveKind: Int32, CaseIterable {
    case single = 0, multi = 1, spawnSingle = 2, spawnMulti = 3, stash = 4
    var isMultiplayer: Bool { self == .multi || self == .spawnMulti }
    var isSinglePlayer: Bool { self == .single || self == .spawnSingle }
    var filePrefix: String {
        switch self {
        case .single: "single_"
        case .multi: "multi_"
        case .spawnSingle: "spawn_"
        case .spawnMulti: "share_"
        case .stash: "stash"
        }
    }
    var label: String {
        switch self {
        case .single: "Single player"
        case .multi: "Multiplayer"
        case .spawnSingle: "Shareware single"
        case .spawnMulti: "Shareware multi"
        case .stash: "Stash"
        }
    }
}

struct BaseItem: Identifiable, Hashable {
    let id: Int
    let name: String
    let type: Int
    let equipLoc: Int
    let uniqueBaseId: Int
    let miscId: Int
    let minMonsterLevel: Int
    let dropRate: Int
    let hellfireOnly: Bool
}

struct Affix: Identifiable, Hashable {
    /// The stat range the affix rolls (its power's parameters), e.g. "+16–20". minVal/maxVal are its gold-value range.
    var rangeLabel: String { param1 == param2 ? "\(param1)" : "\(param1)–\(param2)" }
    let id: Int
    let isSuffix: Bool
    let name: String
    let power: Int
    let param1: Int
    let param2: Int
    let minLevel: Int
    let itemTypes: Int
    let goodEvil: Int
    let okForGood: Bool
    let minVal: Int
    let maxVal: Int
    let hellfireOnly: Bool
}

struct UniqueInfo: Identifiable, Hashable {
    let id: Int
    let name: String
    let uniqueBaseId: Int
    let minLevel: Int
}

struct ClassInfo: Identifiable {
    let id: Int
    let name: String
    let base: (str: Int, mag: Int, dex: Int, vit: Int)
    let max: (str: Int, mag: Int, dex: Int, vit: Int)
}

struct SpellInfo: Identifiable {
    let id: Int
    let name: String
    let bookLevel: Int
    var learnable: Bool { bookLevel >= 0 }
}

@MainActor
final class Engine {
    static let shared = Engine()

    private(set) var baseItems: [BaseItem] = []
    private(set) var prefixes: [Affix] = []
    private(set) var suffixes: [Affix] = []
    private(set) var uniques: [UniqueInfo] = []
    private(set) var classes: [ClassInfo] = []
    private(set) var spells: [SpellInfo] = []
    private(set) var maxLevel = 50
    private var iconCache: [Int32: NSImage] = [:]

    var hasGameData: Bool { dvl_has_game_data() != 0 }
    var hasHellfireData: Bool { dvl_has_hellfire_data() != 0 }

    /// The txtdata folder: inside the app bundle, or vendor/devilutionx/assets when run from the source tree.
    nonisolated static func assetsDirectory() -> String? {
        if let res = Bundle.main.resourceURL?.appendingPathComponent("assets"),
           FileManager.default.fileExists(atPath: res.appendingPathComponent("txtdata").path) {
            return res.path
        }
        return nil // dvlcore falls back to its build-time default
    }

    func start() throws {
        try check(dvl_init(Self.assetsDirectory()))
        loadTables()
    }

    func loadGameData(from folder: URL) throws {
        try check(dvl_load_game_data(folder.path))
        iconCache.removeAll()
    }

    private func loadTables() {
        baseItems = (0..<dvl_base_item_count()).compactMap { i in
            var b = dvl_base_item()
            guard dvl_base_item_get(i, &b) == 0 else { return nil }
            return BaseItem(id: Int(i), name: tupleString(b.name), type: Int(b.item_type), equipLoc: Int(b.equip_loc),
                            uniqueBaseId: Int(b.unique_base_id), miscId: Int(b.misc_id),
                            minMonsterLevel: Int(b.min_monster_level), dropRate: Int(b.drop_rate),
                            hellfireOnly: b.hellfire_only != 0)
        }
        func affixes(_ suffix: Int32) -> [Affix] {
            (0..<dvl_affix_count(suffix)).compactMap { i in
                var a = dvl_affix()
                guard dvl_affix_get(suffix, i, &a) == 0 else { return nil }
                return Affix(id: Int(i), isSuffix: suffix != 0, name: tupleString(a.name), power: Int(a.power),
                             param1: Int(a.param1), param2: Int(a.param2),
                             minLevel: Int(a.min_level), itemTypes: Int(a.item_types), goodEvil: Int(a.good_evil),
                             okForGood: a.ok_for_good != 0, minVal: Int(a.min_val), maxVal: Int(a.max_val),
                             hellfireOnly: a.hellfire_only != 0)
            }
        }
        prefixes = affixes(0)
        suffixes = affixes(1)
        uniques = (0..<dvl_unique_count()).compactMap { i in
            var u = dvl_unique()
            guard dvl_unique_get(i, &u) == 0 else { return nil }
            return UniqueInfo(id: Int(i), name: tupleString(u.name), uniqueBaseId: Int(u.unique_base_id), minLevel: Int(u.min_level))
        }
        classes = (0..<dvl_class_count()).compactMap { i in
            var c = dvl_class_info()
            guard dvl_class_get(i, &c) == 0 else { return nil }
            return ClassInfo(id: Int(i), name: tupleString(c.name),
                             base: (Int(c.base_str), Int(c.base_mag), Int(c.base_dex), Int(c.base_vit)),
                             max: (Int(c.max_str), Int(c.max_mag), Int(c.max_dex), Int(c.max_vit)))
        }
        spells = (0..<dvl_spell_count()).compactMap { i in
            var s = dvl_spell_info()
            guard dvl_spell_get(i, &s) == 0 else { return nil }
            return SpellInfo(id: Int(i), name: tupleString(s.name), bookLevel: Int(s.book_level))
        }
        maxLevel = Int(dvl_max_level())
    }

    func className(_ id: Int) -> String { classes.first { $0.id == id }?.name ?? "Class \(id)" }
    func expForLevel(_ level: Int) -> UInt32 { dvl_exp_for_level(Int32(level)) }
    func baseLifeRaw(cls: Int, level: Int, vit: Int) -> Int32 { dvl_base_life_raw(Int32(cls), Int32(level), Int32(vit)) }
    func baseManaRaw(cls: Int, level: Int, mag: Int) -> Int32 { dvl_base_mana_raw(Int32(cls), Int32(level), Int32(mag)) }

    func describe(_ ref: dvl_item_ref, hellfire: Bool, multiplayer: Bool, heroClass: Int) -> ItemInfo {
        var ref = ref
        var info = dvl_item_info()
        _ = dvl_item_describe(&ref, hellfire ? 1 : 0, multiplayer ? 1 : 0, Int32(heroClass), &info)
        return ItemInfo(info)
    }

    func invSize(_ ref: dvl_item_ref) -> (w: Int, h: Int)? {
        var ref = ref
        var w: Int32 = 0, h: Int32 = 0
        guard dvl_item_inv_size(&ref, &w, &h) == 0 else { return nil }
        return (Int(w), Int(h))
    }

    func icon(cursor: Int32) -> NSImage? {
        if let cached = iconCache[cursor] { return cached }
        var w: Int32 = 0, h: Int32 = 0
        guard dvl_item_icon_size(cursor, &w, &h) == 0, w > 0, h > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: Int(w * h * 4))
        guard dvl_item_icon_rgba(cursor, &pixels, pixels.count) == 0 else { return nil }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(width: Int(w), height: Int(h), bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Int(w) * 4,
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: Int(w), height: Int(h)))
        iconCache[cursor] = image
        return image
    }

    func createInfoIsLegal(_ ci: UInt16, dwBuff: UInt32, idx: Int) -> Bool {
        dvl_create_info_is_legal(ci, dwBuff, Int32(idx)) != 0
    }
}

// MARK: - Items

enum ItemStatus: Int32 { case empty = 0, ok = 1, droppedOnLoad = 2, mpInvalid = 3 }

struct ItemInfo {
    let status: ItemStatus
    let baseName: String
    let name: String
    let quality: Int
    let type: Int
    let equipLoc: Int
    let cursor: Int32
    let uniqueId: Int
    let prefixPower: Int
    let suffixPower: Int
    let minDam: Int, maxDam: Int, armor: Int
    let durability: Int, maxDurability: Int, charges: Int, maxCharges: Int
    /// What a freshly found copy has (before stored values): use these for new items and repairs.
    let freshMaxDurability: Int, freshMaxCharges: Int
    let reqStr: Int, reqMag: Int, reqDex: Int
    let value: Int
    let itemLevel: Int
    let lines: [String]

    init(_ i: dvl_item_info) {
        status = ItemStatus(rawValue: i.status) ?? .empty
        baseName = tupleString(i.base_name)
        name = tupleString(i.name)
        quality = Int(i.quality)
        type = Int(i.item_type)
        equipLoc = Int(i.equip_loc)
        cursor = i.cursor
        uniqueId = Int(i.unique_id)
        prefixPower = Int(i.prefix_power)
        suffixPower = Int(i.suffix_power)
        minDam = Int(i.min_dam); maxDam = Int(i.max_dam); armor = Int(i.armor)
        durability = Int(i.durability); maxDurability = Int(i.max_durability)
        charges = Int(i.charges); maxCharges = Int(i.max_charges)
        freshMaxDurability = Int(i.fresh_max_durability); freshMaxCharges = Int(i.fresh_max_charges)
        reqStr = Int(i.req_str); reqMag = Int(i.req_mag); reqDex = Int(i.req_dex)
        value = Int(i.value)
        itemLevel = Int(i.item_level)
        var lines: [String] = []
        withUnsafeBytes(of: i.lines) { raw in
            for k in 0..<Int(i.num_lines) {
                let line = raw[(k * 96)..<(k * 96 + 96)]
                let end = line.firstIndex(of: 0) ?? line.endIndex
                lines.append(String(decoding: line[line.startIndex..<end], as: UTF8.self))
            }
        }
        self.lines = lines
    }

    /// The colour the game uses for the item's name.
    var nameColor: NSColor {
        switch quality {
        case 1: NSColor(red: 0.45, green: 0.55, blue: 1.0, alpha: 1) // magic: blue
        case 2: NSColor(red: 0.85, green: 0.75, blue: 0.45, alpha: 1) // unique: gold
        default: .labelColor
        }
    }
}

extension dvl_item_ref {
    static var empty: dvl_item_ref { var r = dvl_item_ref(); r.idx = -1; return r }
    var isEmpty: Bool { idx < 0 }
    /// Same item, ignoring CF_HELLFIRE (bit 0): UnPackItem adds it to every item of a Hellfire hero.
    func sameItem(as o: dvl_item_ref) -> Bool {
        idx == o.idx && seed == o.seed && create_info == o.create_info && (dw_buff & ~1) == (o.dw_buff & ~1)
    }
}

// MARK: - Hero

/// A hero as the core sees it (dvl_hero), with Swift accessors for the C arrays.
struct Hero {
    var raw: dvl_hero

    var name: String {
        get { tupleString(raw.name) }
        set { setTupleString(&raw.name, newValue, capacity: Int(DVL_NAME_LEN)) }
    }
    var heroClass: Int { get { Int(raw.hero_class) } set { raw.hero_class = UInt8(clamping: newValue) } }
    var level: Int { get { Int(raw.level) } set { raw.level = UInt8(clamping: newValue) } }
    var statPoints: Int { get { Int(raw.stat_points) } set { raw.stat_points = UInt8(clamping: newValue) } }
    var baseStr: Int { get { Int(raw.base_str) } set { raw.base_str = UInt8(clamping: newValue) } }
    var baseMag: Int { get { Int(raw.base_mag) } set { raw.base_mag = UInt8(clamping: newValue) } }
    var baseDex: Int { get { Int(raw.base_dex) } set { raw.base_dex = UInt8(clamping: newValue) } }
    var baseVit: Int { get { Int(raw.base_vit) } set { raw.base_vit = UInt8(clamping: newValue) } }
    var experience: UInt32 { get { raw.experience } set { raw.experience = newValue } }
    var isHellfire: Bool { raw.is_hellfire != 0 }

    var spellLevels: [UInt8] {
        get { tupleArray(raw.spell_levels, count: Int(DVL_NUM_SPELL_LEVELS), of: UInt8.self) }
        set { setTuple(&raw.spell_levels, newValue) }
    }
    var body: [dvl_item_ref] {
        get { tupleArray(raw.body, count: Int(DVL_NUM_BODY), of: dvl_item_ref.self) }
        set { setTuple(&raw.body, newValue) }
    }
    var inv: [dvl_item_ref] {
        get { tupleArray(raw.inv, count: Int(DVL_NUM_INV), of: dvl_item_ref.self) }
        set { setTuple(&raw.inv, newValue) }
    }
    var belt: [dvl_item_ref] {
        get { tupleArray(raw.belt, count: Int(DVL_NUM_BELT), of: dvl_item_ref.self) }
        set { setTuple(&raw.belt, newValue) }
    }
    var invGrid: [Int8] {
        get { tupleArray(raw.inv_grid, count: Int(DVL_NUM_INV), of: Int8.self) }
        set { setTuple(&raw.inv_grid, newValue) }
    }
    var numInv: Int { get { Int(raw.num_inv) } set { raw.num_inv = UInt8(clamping: newValue) } }

    var maxLife: Double { Double(raw.max_hp_base_raw) / 64 }
    var maxMana: Double { Double(raw.max_mana_base_raw) / 64 }

    func knowsSpell(_ id: Int) -> Bool { id > 0 && (raw.known_spells >> UInt64(id - 1)) & 1 == 1 }
    mutating func setKnows(_ id: Int, _ on: Bool) {
        guard id > 0 else { return }
        let bit: UInt64 = 1 << UInt64(id - 1)
        if on { raw.known_spells |= bit } else { raw.known_spells &= ~bit }
    }

    /// Life and mana bases from the engine's formulas, at full health and mana.
    @MainActor mutating func recomputeLifeAndMana() {
        let life = Engine.shared.baseLifeRaw(cls: heroClass, level: level, vit: baseVit)
        let mana = Engine.shared.baseManaRaw(cls: heroClass, level: level, mag: baseMag)
        raw.max_hp_base_raw = life
        raw.hp_base_raw = life
        raw.max_mana_base_raw = mana
        raw.mana_base_raw = mana
    }

    @MainActor var goldInPiles: Int {
        let gold = Engine.shared.baseItems.first { $0.name == "Gold" }?.id ?? 0
        return inv.prefix(numInv).filter { Int($0.idx) == gold }.reduce(0) { $0 + Int($1.gold_value) }
    }
}

struct DerivedStats {
    var raw: dvl_hero_derived
    var str: Int { Int(raw.str) }
    var mag: Int { Int(raw.mag) }
    var dex: Int { Int(raw.dex) }
    var vit: Int { Int(raw.vit) }
    var life: Double { Double(raw.max_life_raw) / 64 }
    var mana: Double { Double(raw.max_mana_raw) / 64 }
    var coopJoin: Int { Int(raw.mp_join_ok) }
    var coopProblem: String { tupleString(raw.mp_join_problem) }
}

struct Hotkeys {
    var raw: dvl_hotkeys
    var spells: [Int32] {
        get { tupleArray(raw.spell, count: Int(DVL_NUM_HOTKEYS), of: Int32.self) }
        set { setTuple(&raw.spell, newValue) }
    }
    var types: [UInt8] {
        get { tupleArray(raw.spell_type, count: Int(DVL_NUM_HOTKEYS), of: UInt8.self) }
        set { setTuple(&raw.spell_type, newValue) }
    }
}

// MARK: - Save file

@MainActor
final class SaveFile {
    let url: URL
    let kind: SaveKind
    private let handle: OpaquePointer

    init(url: URL) throws {
        guard let h = dvl_save_open(url.path, -1) else { throw CoreError.last() }
        handle = h
        self.url = url
        kind = SaveKind(rawValue: dvl_save_get_kind(h)) ?? .single
    }

    private init(handle: OpaquePointer, url: URL, kind: SaveKind) {
        self.handle = handle
        self.url = url
        self.kind = kind
    }

    /// An empty in-memory save of a kind, to restore an export into a slot.
    static func new(kind: SaveKind, destination: URL) throws -> SaveFile {
        guard let h = dvl_save_new(kind.rawValue) else { throw CoreError.last() }
        return SaveFile(handle: h, url: destination, kind: kind)
    }

    deinit { dvl_save_close(handle) }

    var hasGame: Bool { dvl_save_has_file(handle, "game") != 0 }
    var isDirty: Bool { dvl_save_is_dirty(handle) != 0 }

    func hero(fromGame: Bool) throws -> Hero {
        var h = dvl_hero()
        try check(dvl_hero_get(handle, fromGame ? 1 : 0, &h))
        return Hero(raw: h)
    }

    /// The copy the game will actually use: the saved game for single-player heroes that have one.
    func liveHero() throws -> Hero { try hero(fromGame: kind.isSinglePlayer && hasGame) }

    func apply(_ hero: Hero) throws {
        var raw = hero.raw
        try check(dvl_hero_set(handle, &raw))
    }

    func simulateLoad() throws -> (Hero, DerivedStats) {
        var h = dvl_hero()
        var d = dvl_hero_derived()
        try check(dvl_hero_simulate_load(handle, &h, &d))
        return (Hero(raw: h), DerivedStats(raw: d))
    }

    func hotkeys() -> Hotkeys? {
        var hk = dvl_hotkeys()
        return dvl_hotkeys_get(handle, &hk) == 0 ? Hotkeys(raw: hk) : nil
    }

    func setHotkeys(_ hk: Hotkeys) throws {
        var raw = hk.raw
        try check(dvl_hotkeys_set(handle, &raw))
    }

    func stashGold(multiplayer: Bool) -> UInt32? {
        var gold: UInt32 = 0
        return dvl_stash_gold_get(handle, multiplayer ? 1 : 0, &gold) == 0 ? gold : nil
    }

    func setStashGold(_ gold: UInt32, multiplayer: Bool) throws {
        try check(dvl_stash_gold_set(handle, multiplayer ? 1 : 0, gold))
    }

    func file(_ name: String) -> Data? {
        var ptr: UnsafePointer<UInt8>?
        var size = 0
        guard dvl_save_file(handle, name, &ptr, &size) == 0, let ptr else { return nil }
        return Data(bytes: ptr, count: size)
    }

    func setFile(_ name: String, _ data: Data) throws {
        _ = try data.withUnsafeBytes { buf in
            try check(dvl_save_set_file(handle, name, buf.bindMemory(to: UInt8.self).baseAddress, data.count))
        }
    }

    /// Safe write: staging file, verification, timestamped backup, atomic replace. Returns the backup path.
    @discardableResult
    func write(to dest: URL? = nil, backupDirectory: URL) throws -> String? {
        var buf = [CChar](repeating: 0, count: 1024)
        try check(dvl_save_write(handle, (dest ?? url).path, backupDirectory.path, &buf, buf.count))
        let path = String(cString: buf)
        return path.isEmpty ? nil : path
    }
}
