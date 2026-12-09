// Item forge: pick a base item and an affix combination or unique, and search for a seed that the
// engine's own generator turns into exactly that item (docs/FORMAT.md §4).
import CDvlCore
import Foundation
import SwiftUI

// Creation flags (items.h icreateinfo_flag).
let CF_ONLYGOOD: UInt16 = 1 << 6, CF_UPER15: UInt16 = 1 << 7, CF_UNIQUE: UInt16 = 1 << 9, CF_SMITHPREMIUM: UInt16 = 1 << 11
let CF_HELLFIRE: UInt32 = 1

/// Runs inside a worker process: `--forge-worker idx ci dwbuff prefix suffix uid minPre minSuf minAC minMaxDam start count`.
enum ForgeWorker {
    static func run(_ args: [String]) -> Int32 {
        guard args.count == 12 else { print("ERROR usage"); return 2 }
        let n = args.map { Int64($0) ?? 0 }
        guard dvl_init(Engine.assetsDirectory()) == 0 else { print("ERROR \(String(cString: dvl_last_error()))"); return 1 }
        var t = dvl_forge_target()
        t.idx = Int32(n[0]); t.create_info = UInt16(n[1]); t.dw_buff = UInt32(n[2])
        t.prefix = Int32(n[3]); t.suffix = Int32(n[4]); t.unique_id = Int32(n[5])
        t.min_prefix_value = Int32(n[6]); t.min_suffix_value = Int32(n[7]); t.min_armor = Int32(n[8]); t.min_max_dam = Int32(n[9])
        var seed: UInt32 = 0
        let rc = dvl_forge_search(&t, UInt32(truncatingIfNeeded: n[10]), UInt32(truncatingIfNeeded: n[11]), &seed)
        print(rc == 1 ? "FOUND \(seed)" : rc == 0 ? "NONE" : "ERROR \(String(cString: dvl_last_error()))")
        return 0
    }
}

/// Runs the search across one worker process per CPU core, in rounds over the 32-bit seed space.
@MainActor
@Observable
final class ForgeSearch {
    var running = false
    var searched: UInt64 = 0
    var found: UInt32?
    var failure: String?
    private var processes: [Process] = []
    private var cancelled = false

    func start(_ t: dvl_forge_target) {
        running = true; found = nil; failure = nil; searched = 0; cancelled = false
        let workers = max(2, ProcessInfo.processInfo.activeProcessorCount - 1)
        let chunk: UInt64 = 20_000_000
        Task {
            var next: UInt64 = 1
            while running, !cancelled, found == nil, next < (1 << 32) {
                let results = await withTaskGroup(of: String.self) { group -> [String] in
                    for k in 0..<workers {
                        let start = next + UInt64(k) * chunk
                        guard start < (1 << 32) else { break }
                        let count = min(chunk, (1 << 32) - start)
                        group.addTask { await self.runWorker(t, start: start, count: count) }
                    }
                    var out: [String] = []
                    for await r in group { out.append(r) }
                    return out
                }
                next += UInt64(workers) * chunk
                searched = min(next - 1, 1 << 32)
                if let hit = results.compactMap({ $0.hasPrefix("FOUND ") ? UInt32($0.dropFirst(6)) : nil }).min() {
                    found = hit
                } else if let err = results.first(where: { $0.hasPrefix("ERROR") }) {
                    failure = err
                    break
                }
            }
            if found == nil && failure == nil && !cancelled {
                failure = "No seed in the whole 32-bit range gives that combination. Try a different item level or source."
            }
            running = false
        }
    }

    func cancel() {
        cancelled = true
        running = false
        processes.forEach { $0.terminate() }
    }

    private func runWorker(_ t: dvl_forge_target, start: UInt64, count: UInt64) async -> String {
        let p = Process()
        p.executableURL = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        p.arguments = ["--forge-worker"] + [Int64(t.idx), Int64(t.create_info), Int64(t.dw_buff), Int64(t.prefix), Int64(t.suffix),
                                            Int64(t.unique_id), Int64(t.min_prefix_value), Int64(t.min_suffix_value),
                                            Int64(t.min_armor), Int64(t.min_max_dam), Int64(start), Int64(count)].map(String.init)
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        processes.append(p)
        return await withCheckedContinuation { cont in
            p.terminationHandler = { _ in
                let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                cont.resume(returning: out.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            do { try p.run() } catch { cont.resume(returning: "ERROR \(error.localizedDescription)") }
        }
    }
}

enum ForgeSource: String, CaseIterable, Identifiable {
    case dungeon = "Monster drop"
    case uniqueMonster = "Unique monster drop"
    case premium = "Griswold's premium stock"
    var id: String { rawValue }
}

struct ForgeView: View {
    @Bindable var document: HeroDocument
    @State private var baseFilter = ""
    @State private var baseId: Int?
    @State private var wantUnique = false
    @State private var source = ForgeSource.dungeon
    @State private var level = 30
    @State private var prefix = -1
    @State private var suffix = -1
    @State private var uniqueId = -1
    @State private var bestValues = false
    @State private var search = ForgeSearch()
    @State private var placed: String?

    private var engine: Engine { Engine.shared }
    private var hellfire: Bool { document.hero.isHellfire }
    private var base: BaseItem? { engine.baseItems.first { $0.id == baseId } }

    /// ItemType -> AffixItemType bits (items.cpp GetItemBonus; AffixItemType in tables/itemdat.h).
    private func affixMask(_ type: Int) -> Int {
        switch type {
        case 1, 2, 4: 1 << 3 // sword, axe, mace: Weapon
        case 3: 1 << 1 // bow
        case 5: 1 << 4 // shield
        case 6, 7, 8, 9: 1 << 5 // armours, helm
        case 10: 1 << 2 // staff
        case 12, 13: 1 << 0 // ring, amulet: Misc
        default: 0
        }
    }

    private var bases: [BaseItem] {
        engine.baseItems.filter { b in
            b.dropRate > 0 && affixMask(b.type) != 0 && (hellfire || !b.hellfireOnly)
                && (baseFilter.isEmpty || b.name.localizedCaseInsensitiveContains(baseFilter))
        }
    }

    private var createInfo: UInt16 {
        var ci = UInt16(level)
        switch source {
        case .dungeon: ci |= CF_ONLYGOOD
        case .uniqueMonster: ci |= CF_UPER15
        case .premium: ci |= CF_SMITHPREMIUM
        }
        if wantUnique { ci = UInt16(level) | CF_UPER15 | CF_UNIQUE }
        return ci
    }

    /// The bonus level that picks affixes (GetItemBLevel): +4 for unique-monster drops.
    private var bonusLevel: Int { source == .uniqueMonster || wantUnique ? level + 4 : level }

    private func reachable(_ a: Affix) -> Bool {
        guard let base else { return false }
        let lo = min(bonusLevel / 2, 25)
        return a.itemTypes & affixMask(base.type) != 0 && a.minLevel >= lo && a.minLevel <= bonusLevel
            && (hellfire || !a.hellfireOnly) && a.okForGood // only-good sources (dungeon flag, premium, unique monster) need PLOk
    }

    private var legalLevels: [Int] {
        guard let base else { return [] }
        return (1...63).filter { lv in
            var ci = UInt16(lv)
            if wantUnique { ci |= CF_UPER15 | CF_UNIQUE } else {
                switch source {
                case .dungeon: ci |= CF_ONLYGOOD
                case .uniqueMonster: ci |= CF_UPER15
                case .premium: ci |= CF_SMITHPREMIUM
                }
            }
            return engine.createInfoIsLegal(ci, dwBuff: hellfire ? CF_HELLFIRE : 0, idx: base.id)
        }
    }

    private var uniquesForBase: [UniqueInfo] {
        guard let base else { return [] }
        return engine.uniques.filter { $0.uniqueBaseId == base.uniqueBaseId && $0.uniqueBaseId != 0 }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            GroupBox("1. Base item") {
                VStack {
                    TextField("Search", text: $baseFilter).textFieldStyle(.roundedBorder)
                    List(bases, selection: $baseId) { b in
                        Text(b.name + (b.hellfireOnly ? "  (Hellfire)" : "")).tag(b.id)
                    }
                }
            }
            .frame(width: 240)

            VStack(alignment: .leading, spacing: 16) {
            GroupBox("2. What to make") {
                Form {
                    Picker("Kind", selection: $wantUnique) {
                        Text("Magic item (prefix / suffix)").tag(false)
                        Text("Unique item").tag(true)
                    }
                    .pickerStyle(.radioGroup)
                    if !wantUnique {
                        Picker("Source", selection: $source) { ForEach(ForgeSource.allCases) { Text($0.rawValue).tag($0) } }
                    }
                    Picker("Item level", selection: $level) {
                        ForEach(legalLevels, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .help("Only levels a real monster, unique monster or shop can produce, so co-op players accept the item.")
                    if wantUnique {
                        Picker("Unique", selection: $uniqueId) {
                            Text("Choose…").tag(-1)
                            ForEach(uniquesForBase) { u in Text("\(u.name) (level \(u.minLevel)+)").tag(u.id) }
                        }
                        if uniquesForBase.isEmpty && base != nil { Text("No uniques use this base item.").foregroundStyle(.secondary) }
                    } else {
                        Picker("Prefix", selection: $prefix) {
                            Text("Any or none").tag(-1)
                            Text("None").tag(-2)
                            ForEach(engine.prefixes.filter(reachable)) { a in Text(verbatim: "\(a.name) (\(a.rangeLabel))").tag(a.id) }
                        }
                        Picker("Suffix", selection: $suffix) {
                            Text("Any or none").tag(-1)
                            Text("None").tag(-2)
                            ForEach(engine.suffixes.filter(reachable)) { a in Text(verbatim: "of \(a.name) (\(a.rangeLabel))").tag(a.id) }
                        }
                        Toggle("Best possible values", isOn: $bestValues)
                            .help("Only accept the top roll for each chosen affix. Takes longer.")
                        if let warning = goodEvilWarning { Text(warning).foregroundStyle(.orange).font(.caption) }
                    }
                }
                .onChange(of: baseId) { _, _ in resetForBase() }
                .onChange(of: source) { _, _ in clampLevel() }
                .onChange(of: wantUnique) { _, _ in clampLevel() }
                .onChange(of: uniqueId) { _, _ in pickUniqueLevel() }
            }
            .frame(maxWidth: .infinity)

            GroupBox("3. Search") {
                VStack(alignment: .leading, spacing: 10) {
                    if search.running {
                        ProgressView(value: Double(search.searched), total: Double(UInt64(1) << 32)) {
                            Text("Searching seeds… \(search.searched.formatted()) tried")
                        }
                        Button("Stop") { search.cancel() }
                    } else {
                        Button("Find a seed") { startSearch() }
                            .buttonStyle(.borderedProminent)
                            .disabled(base == nil || (wantUnique && uniqueId < 0) || legalLevels.isEmpty)
                    }
                    if let failure = search.failure { Text(failure).foregroundStyle(.red).font(.caption) }
                    if let seed = search.found, let ref = resultRef(seed) {
                        let info = engine.describe(ref, hellfire: hellfire, multiplayer: document.multiplayer, heroClass: document.hero.heroClass)
                        HStack(alignment: .top) {
                            let m = IconModel(ref, hero: document.hero, multiplayer: document.multiplayer)
                            GridItemView(image: m.image, name: m.name, warn: m.warn, selected: false)
                                .frame(width: (m.image?.size.width ?? 28) * IconScale, height: (m.image?.size.height ?? 28) * IconScale)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(info.name).font(.headline).foregroundStyle(Color(nsColor: info.nameColor))
                                if info.maxDam > 0 { Text("Damage \(info.minDam)–\(info.maxDam)") }
                                if info.armor > 0 { Text("Armor \(info.armor)") }
                                ForEach(info.lines, id: \.self) { Text($0).foregroundStyle(.blue) }
                                Text("seed \(seed) · item level \(info.itemLevel)").font(.caption.monospaced()).foregroundStyle(.secondary)
                                Text(info.status == .ok ? "Legal: co-op players accept it." : "Warning: not accepted in co-op.")
                                    .font(.caption).foregroundStyle(info.status == .ok ? .green : .orange)
                            }
                        }
                        Button("Add to inventory") { add(ref) }
                    }
                    if let placed { Text(placed).font(.caption).foregroundStyle(.green) }
                    Text("The engine regenerates items from base, flags and seed on every load, so a forged item is indistinguishable from a real drop.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            }
        }
        .padding()
    }

    private var goodEvilWarning: String? {
        guard prefix >= 0, suffix >= 0,
              let p = engine.prefixes.first(where: { $0.id == prefix }), let s = engine.suffixes.first(where: { $0.id == suffix })
        else { return nil }
        // goodorevil: GOE_ANY 0, GOE_EVIL 1, GOE_GOOD 2; a good prefix never pairs with an evil suffix.
        if (p.goodEvil == 2 && s.goodEvil == 1) || (p.goodEvil == 1 && s.goodEvil == 2) {
            return "These two can never roll together (one is good, one is evil)."
        }
        return nil
    }

    private func resetForBase() { prefix = -1; suffix = -1; uniqueId = -1; search.found = nil; clampLevel() }

    private func clampLevel() {
        let levels = legalLevels
        if !levels.contains(level) { level = levels.last(where: { $0 <= 30 }) ?? levels.last ?? 1 }
    }

    /// For a unique: the lowest legal unique-monster level whose bonus level (+4) reaches the unique's minimum.
    private func pickUniqueLevel() {
        guard let u = engine.uniques.first(where: { $0.id == uniqueId }) else { return }
        if let lv = legalLevels.first(where: { $0 + 4 >= u.minLevel }) { level = lv }
    }

    /// CheckUnique picks validUniques[size - 1 - offset]; CF_UIDOFFSET (dwBuff bits 1-4) reaches the others.
    private var uidOffset: Int {
        guard wantUnique, let base, uniqueId >= 0 else { return 0 }
        let valid = engine.uniques.filter { $0.uniqueBaseId == base.uniqueBaseId && $0.minLevel <= bonusLevel }.map(\.id)
        guard let pos = valid.firstIndex(of: uniqueId) else { return 0 }
        return valid.count - 1 - pos
    }

    private var target: dvl_forge_target {
        var t = dvl_forge_target()
        t.idx = Int32(base?.id ?? -1)
        t.create_info = createInfo
        t.dw_buff = (hellfire ? CF_HELLFIRE : 0) | UInt32(uidOffset << 1)
        t.prefix = wantUnique ? -1 : Int32(prefix)
        t.suffix = wantUnique ? -1 : Int32(suffix)
        t.unique_id = wantUnique ? Int32(uniqueId) : -1
        t.min_prefix_value = Int32.min
        t.min_suffix_value = Int32.min
        t.min_armor = Int32.min
        t.min_max_dam = Int32.min
        if bestValues && !wantUnique {
            if prefix >= 0, let p = engine.prefixes.first(where: { $0.id == prefix }) { t.min_prefix_value = Int32(p.maxVal) }
            if suffix >= 0, let s = engine.suffixes.first(where: { $0.id == suffix }) { t.min_suffix_value = Int32(s.maxVal) }
        }
        return t
    }

    private func startSearch() {
        placed = nil
        if wantUnique && uidOffset > 15 { search.failure = "That unique is out of reach for this base (offset too large)."; return }
        search.start(target)
    }

    private func resultRef(_ seed: UInt32) -> dvl_item_ref? {
        guard let base else { return nil }
        var r = dvl_item_ref.empty
        r.idx = Int32(base.id)
        r.create_info = createInfo
        r.dw_buff = target.dw_buff
        r.seed = seed
        r.identified = 1
        // Durability and charges at their maximum, as freshly found.
        let info = engine.describe(r, hellfire: hellfire, multiplayer: document.multiplayer, heroClass: document.hero.heroClass)
        // (The fresh values: this ref has no stored durability or charges yet, so the stored ones would be 0.)
        r.max_durability = UInt8(clamping: info.freshMaxDurability)
        r.durability = r.max_durability
        r.max_charges = UInt8(clamping: info.freshMaxCharges)
        r.charges = r.max_charges
        return r
    }

    private func add(_ ref: dvl_item_ref) {
        var h = document.hero
        guard let spot = h.firstFreeSpot(for: ref) else { placed = "No room in the inventory."; return }
        do {
            try h.place(ref, atTopLeft: spot)
            document.hero = h
            placed = "Added to the inventory. Press Save to write it."
        } catch { placed = error.localizedDescription }
    }
}
