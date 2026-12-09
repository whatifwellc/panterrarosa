// App state: the hero library, the hero being edited, and safety checks.
import AppKit
import CDvlCore
import Foundation
import Observation

enum Paths {
    /// DevilutionX's save folder on macOS: SDL_GetPrefPath("diasurgical", "devilution") (docs/FORMAT.md §1).
    static var standardSaveFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/diasurgical/devilution", isDirectory: true)
    }

    /// Where the AI build's launcher (play-ai-build.command) keeps its heroes.
    static var aiBuildSaveFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("DevilutionX-testplay/saves", isDirectory: true)
    }

    /// diablo.ini for a save folder: next to the saves, or one level up when the game runs with a separate
    /// --config-dir (as the AI build's launcher does).
    static func configFile(forSaveFolder folder: URL) -> URL {
        let inside = folder.appendingPathComponent("diablo.ini")
        let parent = folder.deletingLastPathComponent().appendingPathComponent("diablo.ini")
        if !FileManager.default.fileExists(atPath: inside.path), FileManager.default.fileExists(atPath: parent.path) { return parent }
        return inside
    }

    /// Backups live outside the save folder so the game never sees them.
    static var backupRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/PanterraRosa/Backups", isDirectory: true)
    }

    static func backupFolder(for saveURL: URL) -> URL {
        let name = saveURL.deletingPathExtension().lastPathComponent
        let folder = saveURL.deletingLastPathComponent().standardizedFileURL
        if folder.path == standardSaveFolder.standardizedFileURL.path {
            return backupRoot.appendingPathComponent(name, isDirectory: true)
        }
        // Other folders have their own single_0.sv and so on: keep their backups apart.
        let tag = folder.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
            .map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
        return backupRoot.appendingPathComponent("Other folders", isDirectory: true)
            .appendingPathComponent(tag, isDirectory: true).appendingPathComponent(name, isDirectory: true)
    }
}

/// True while the DevilutionX game is running: writing a save then would race the game's own saves.
/// Matches the game only (its bundle id or its executable name), never this editor.
@MainActor
func devilutionXIsRunning() -> Bool {
    let me = ProcessInfo.processInfo.processIdentifier
    return NSWorkspace.shared.runningApplications.contains { app in
        guard app.processIdentifier != me else { return false }
        if app.bundleIdentifier?.lowercased() == "com.diasurgical.devilutionx" { return true }
        return app.executableURL?.lastPathComponent.lowercased() == "devilutionx"
    }
}

/// A folder of DevilutionX saves shown in the hero list.
struct SaveFolder: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let name: String
    /// Folders the user added (the built-in ones can't be removed).
    let removable: Bool
}

struct HeroEntry: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let folder: SaveFolder
    let kind: SaveKind
    let slot: Int
    let name: String
    let heroClass: Int
    let level: Int
    let hasGame: Bool
    let hellfire: Bool
}

@MainActor
@Observable
final class Library {
    private static let extraFoldersKey = "extraSaveFolders"
    private(set) var folders: [SaveFolder] = []
    /// DIABDAT.MPQ lives in the real DevilutionX folder even when testing against a scratch save folder.
    var gameDataFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/diasurgical/devilution", isDirectory: true)
    private(set) var heroes: [HeroEntry] = []
    private(set) var unreadable: [(URL, String)] = []
    private(set) var startupError: String?

    /// The standard DevilutionX folder, the AI build's folder if it exists, and folders the user added.
    /// DVL_SAVE_DIR (testing) replaces them all with one folder.
    private func loadFolders() {
        let fm = FileManager.default
        if let dir = ProcessInfo.processInfo.environment["DVL_SAVE_DIR"] {
            folders = [SaveFolder(url: URL(fileURLWithPath: dir, isDirectory: true), name: "Test folder", removable: false)]
            return
        }
        var list = [SaveFolder(url: Paths.standardSaveFolder, name: "DevilutionX", removable: false)]
        if fm.fileExists(atPath: Paths.aiBuildSaveFolder.path) {
            list.append(SaveFolder(url: Paths.aiBuildSaveFolder, name: "AI build", removable: false))
        }
        for path in UserDefaults.standard.stringArray(forKey: Self.extraFoldersKey) ?? [] {
            let url = URL(fileURLWithPath: path, isDirectory: true)
            if !list.contains(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) {
                list.append(SaveFolder(url: url, name: url.lastPathComponent, removable: true))
            }
        }
        folders = list
    }

    func addFolder(_ url: URL) {
        var paths = UserDefaults.standard.stringArray(forKey: Self.extraFoldersKey) ?? []
        if !paths.contains(url.path) { paths.append(url.path) }
        UserDefaults.standard.set(paths, forKey: Self.extraFoldersKey)
        refresh()
    }

    func removeFolder(_ folder: SaveFolder) {
        let paths = (UserDefaults.standard.stringArray(forKey: Self.extraFoldersKey) ?? []).filter { $0 != folder.url.path }
        UserDefaults.standard.set(paths, forKey: Self.extraFoldersKey)
        refresh()
    }

    func start() {
        do {
            try Engine.shared.start()
        } catch {
            startupError = "Couldn't load DevilutionX's data tables: \(error.localizedDescription)"
            return
        }
        // Game data is optional: icons, item sizes and the co-op check need it.
        try? Engine.shared.loadGameData(from: gameDataFolder)
        refresh()
    }

    func refresh() {
        loadFolders()
        var found: [HeroEntry] = []
        var bad: [(URL, String)] = []
        for folder in folders {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder.url, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension.lowercased() == "sv" {
            let base = url.deletingPathExtension().lastPathComponent
            guard let kind = SaveKind.allCases.first(where: { $0 != .stash && base.hasPrefix($0.filePrefix) }),
                  let slot = Int(base.dropFirst(kind.filePrefix.count))
            else { continue }
            do {
                let save = try SaveFile(url: url)
                let hero = try save.liveHero()
                found.append(HeroEntry(url: url, folder: folder, kind: kind, slot: slot, name: hero.name, heroClass: hero.heroClass,
                                       level: hero.level, hasGame: save.hasGame, hellfire: hero.isHellfire))
            } catch {
                bad.append((url, error.localizedDescription))
            }
        }
        }
        heroes = found.sorted { ($0.kind.rawValue, $0.slot) < ($1.kind.rawValue, $1.slot) }
        unreadable = bad
    }

    func firstFreeSlot(kind: SaveKind, in folder: SaveFolder) -> Int {
        let used = Set(heroes.filter { $0.kind == kind && $0.folder == folder }.map(\.slot))
        return (0..<99).first { !used.contains($0) } ?? 98
    }

    func url(kind: SaveKind, slot: Int, in folder: SaveFolder) -> URL {
        folder.url.appendingPathComponent("\(kind.filePrefix)\(slot).sv")
    }
}

/// One hero being edited. Edits change `hero`; `preview()` applies them to the in-memory save and runs the
/// game's own load path to show what the game will make of them. Nothing touches disk until `save()`.
@MainActor
@Observable
final class HeroDocument {
    let entry: HeroEntry
    private(set) var file: SaveFile
    private(set) var original: Hero
    var hero: Hero { didSet { scheduleRefresh() } }
    private(set) var loaded: Hero?
    private(set) var derived: DerivedStats?
    private(set) var warnings: [String] = []
    var unlocked = false
    var lastMessage: String?
    var hotkeys: Hotkeys?
    private var refreshPending = false

    var kind: SaveKind { entry.kind }
    var multiplayer: Bool { entry.kind.isMultiplayer }
    var editsGameFile: Bool { entry.kind.isSinglePlayer && file.hasGame }
    var hasEdits: Bool {
        withUnsafeBytes(of: hero.raw) { a in withUnsafeBytes(of: original.raw) { b in !a.elementsEqual(b) } }
            || hotkeysChanged
    }
    private var originalHotkeys: Hotkeys?
    private var hotkeysChanged: Bool {
        guard let a = hotkeys, let b = originalHotkeys else { return false }
        return withUnsafeBytes(of: a.raw) { x in withUnsafeBytes(of: b.raw) { y in !x.elementsEqual(y) } }
    }

    init(entry: HeroEntry) throws {
        self.entry = entry
        let f = try SaveFile(url: entry.url)
        let h = try f.liveHero()
        file = f
        original = h
        hero = h
        hotkeys = f.hotkeys()
        originalHotkeys = f.hotkeys()
        refresh()
    }

    private func scheduleRefresh() {
        guard !refreshPending else { return }
        refreshPending = true
        DispatchQueue.main.async { [weak self] in
            self?.refreshPending = false
            self?.refresh()
        }
    }

    /// Apply to the in-memory save and simulate the game's load.
    func refresh() {
        do {
            try file.apply(hero)
            let (l, d) = try file.simulateLoad()
            loaded = l
            derived = d
            warnings = Self.differences(edited: hero, loaded: l, derived: d, multiplayer: multiplayer)
        } catch {
            warnings = ["Preview failed: \(error.localizedDescription)"]
        }
    }

    /// What the game will silently change on load (the "rejected edits").
    static func differences(edited h: Hero, loaded l: Hero, derived d: DerivedStats, multiplayer: Bool) -> [String] {
        var out: [String] = []
        let pairs: [(String, Int, Int)] = [
            ("Level", h.level, l.level), ("Strength", h.baseStr, l.baseStr), ("Magic", h.baseMag, l.baseMag),
            ("Dexterity", h.baseDex, l.baseDex), ("Vitality", h.baseVit, l.baseVit),
            ("Unspent stat points", h.statPoints, l.statPoints),
        ]
        for (name, want, got) in pairs where want != got {
            out.append("\(name) will load as \(got), not \(want).")
        }
        if h.experience != l.experience { out.append("Experience will load as \(l.experience) (capped for level \(l.level)).") }
        let a = h.spellLevels, b = l.spellLevels
        for i in 0..<min(a.count, b.count) where a[i] != b[i] {
            let name = Engine.shared.spells.first { $0.id == i }?.name ?? "Spell \(i)"
            out.append("\(name) will load at level \(b[i]), not \(a[i]).")
        }
        func lost(_ want: [dvl_item_ref], _ got: [dvl_item_ref], _ area: String) {
            for (i, r) in want.enumerated() where !r.isEmpty && (i >= got.count || !got[i].sameItem(as: r)) {
                out.append("\(area) slot \(i + 1): the game will drop or change this item.")
            }
        }
        lost(h.body, l.body, "Equipment")
        lost(Array(h.inv.prefix(h.numInv)), Array(l.inv.prefix(l.numInv)), "Inventory")
        lost(h.belt, l.belt, "Belt")
        if multiplayer && d.coopJoin == 0 {
            out.append("Co-op: other players will refuse this hero (\(d.coopProblem)).")
        }
        return out
    }

    /// Re-read the file from disk (after a restore replaced it).
    func reload() throws {
        file = try SaveFile(url: entry.url)
        original = try file.liveHero()
        hero = original
        hotkeys = file.hotkeys()
        originalHotkeys = hotkeys
    }

    func revert() {
        hero = original
        hotkeys = originalHotkeys
        lastMessage = "Reverted to the file on disk."
    }

    /// Backup + safe write. Refuses while DevilutionX is running.
    func save() throws {
        if devilutionXIsRunning() {
            throw CoreError(message: "DevilutionX is running. Quit it first: it would overwrite these edits with its own saves.")
        }
        try file.apply(hero)
        if let hotkeys, hotkeysChanged { try file.setHotkeys(hotkeys) }
        let backup = try file.write(backupDirectory: Paths.backupFolder(for: file.url))
        // Re-read what is now on disk so `original` matches it exactly.
        file = try SaveFile(url: entry.url)
        original = try file.liveHero()
        hero = original
        hotkeys = file.hotkeys()
        originalHotkeys = hotkeys
        lastMessage = backup.map { "Saved. Backup: \(($0 as NSString).lastPathComponent)" } ?? "Saved."
    }
}
