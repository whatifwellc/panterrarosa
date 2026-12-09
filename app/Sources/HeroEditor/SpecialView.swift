// The original trainer's "Special Hacks" plus the hacks that are save or ini edits (docs/PARITY.md).
import CDvlCore
import SwiftUI

struct SpecialView: View {
    @Bindable var document: HeroDocument
    @Environment(Library.self) private var library
    @State private var stashSP: UInt32?
    @State private var stashMP: UInt32?
    @State private var stashMessage: String?
    @State private var ini: IniFile

    init(document: HeroDocument) {
        _document = Bindable(document)
        _ini = State(initialValue: IniFile(url: Paths.configFile(forSaveFolder: document.entry.folder.url)))
    }

    private var spells: [SpellInfo] { Engine.shared.spells.filter { $0.id > 0 } }
    private let spellTypes = ["Skill", "Spell", "Scroll", "Staff charges"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hotkeysBox
                HStack(alignment: .top, spacing: 16) {
                    earsBox
                    warpsBox
                }
                HStack(alignment: .top, spacing: 16) {
                    stashBox
                    iniBox
                }
            }
            .padding()
        }
        .onAppear(perform: loadStash)
    }

    // MARK: hotkeys

    private var hotkeysBox: some View {
        GroupBox("Spell hot keys and the readied spell (set before the game starts)") {
            if let hk = document.hotkeys {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                    GridRow {
                        Text("Readied spell").bold()
                        spellPicker(get: { hk.raw.readied_spell }, set: { v in document.hotkeys?.raw.readied_spell = v })
                        typePicker(get: { hk.raw.readied_type }, set: { v in document.hotkeys?.raw.readied_type = v })
                    }
                    ForEach(0..<Int(DVL_NUM_HOTKEYS), id: \.self) { i in
                        GridRow {
                            Text(i < 4 ? "F\(i + 5)" : "Hot key \(i + 1)")
                            spellPicker(get: { hk.spells[i] }, set: { v in var s = document.hotkeys!.spells; s[i] = v; document.hotkeys!.spells = s })
                            typePicker(get: { hk.types[i] }, set: { v in var t = document.hotkeys!.types; t[i] = v; document.hotkeys!.types = t })
                        }
                    }
                }
                Text("DevilutionX has 12 spell hot keys; F5–F8 are the first four. Saved with the hero.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("This save has no hotkeys file yet; DevilutionX creates one the first time it saves the hero.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func spellPicker(get: @escaping () -> Int32, set: @escaping (Int32) -> Void) -> some View {
        Picker("", selection: Binding(get: get, set: set)) {
            Text("None").tag(Int32(-1))
            ForEach(spells) { s in Text(s.name).tag(Int32(s.id)) }
        }
        .labelsHidden().frame(width: 200)
    }

    private func typePicker(get: @escaping () -> UInt8, set: @escaping (UInt8) -> Void) -> some View {
        Picker("", selection: Binding(get: get, set: set)) {
            ForEach(0..<spellTypes.count, id: \.self) { i in Text(spellTypes[i]).tag(UInt8(i)) }
            Text("None").tag(UInt8(4))
        }
        .labelsHidden().frame(width: 140)
    }

    // MARK: ears

    private var earIndex: Int? { Engine.shared.baseItems.first { $0.name == "Ear" }?.id }

    private var earsBox: some View {
        GroupBox("Ears") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Your dropped ear carries your hero's name (Character tab). Ears you carry can be renamed here.")
                    .font(.caption).foregroundStyle(.secondary)
                let ears = (0..<document.hero.numInv).filter { Int(document.hero.inv[$0].idx) == earIndex }
                if ears.isEmpty { Text("No ears in the inventory.").foregroundStyle(.secondary) }
                ForEach(ears, id: \.self) { i in
                    TextField("Ear name", text: Binding(get: { earName(i) }, set: { setEarName(i, $0) }))
                        .textFieldStyle(.roundedBorder)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func earName(_ i: Int) -> String {
        var ref = document.hero.inv[i]
        var buf = [CChar](repeating: 0, count: 17)
        return dvl_item_ear_name(&ref, &buf) == 0 ? String(cString: buf) : ""
    }

    private func setEarName(_ i: Int, _ name: String) {
        var h = document.hero
        var list = h.inv
        let ascii = String(name.unicodeScalars.filter { $0.isASCII }.prefix(16))
        guard dvl_item_set_ear_name(&list[i], ascii) == 0 else { return }
        h.inv = list
        document.hero = h
    }

    // MARK: warps

    private var warpsBox: some View {
        GroupBox("Town stairs (get into any level)") {
            VStack(alignment: .leading, spacing: 6) {
                if document.multiplayer {
                    Text("In multiplayer every town staircase is already open.").foregroundStyle(.secondary)
                } else if !document.editsGameFile {
                    Text("Only a single-player hero with a saved game keeps these (the hero file never stores them).")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(["Catacombs", "Caves", "Hell"].enumerated()), id: \.offset) { bit, name in
                        Toggle("\(name) stairs open", isOn: Binding(
                            get: { document.hero.raw.town_warps & (1 << bit) != 0 },
                            set: { on in var h = document.hero; if on { h.raw.town_warps |= UInt8(1 << bit) } else { h.raw.town_warps &= ~UInt8(1 << bit) }; document.hero = h }))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: stash

    private var stashURL: URL { document.entry.folder.url.appendingPathComponent("stash.sv") }

    private var stashBox: some View {
        GroupBox("Stash gold (shared by all heroes): unlimited gold for shops") {
            VStack(alignment: .leading, spacing: 8) {
                LabeledContent("Single player") {
                    TextField("", value: Binding(get: { Int(stashSP ?? 0) }, set: { stashSP = UInt32(clamping: max(0, $0)) }), format: .number)
                        .frame(width: 130)
                }
                LabeledContent("Multiplayer") {
                    TextField("", value: Binding(get: { Int(stashMP ?? 0) }, set: { stashMP = UInt32(clamping: max(0, $0)) }), format: .number)
                        .frame(width: 130)
                }
                HStack {
                    Button("Set both to 1,000,000") { stashSP = 1_000_000; stashMP = 1_000_000 }
                    Button("Save stash") { saveStash() }
                }
                Text("Shops spend inventory gold plus stash gold. Writes stash.sv with a backup.").font(.caption).foregroundStyle(.secondary)
                if let stashMessage { Text(stashMessage).font(.caption) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func loadStash() {
        guard let s = try? SaveFile(url: stashURL) else { return }
        stashSP = s.stashGold(multiplayer: false)
        stashMP = s.stashGold(multiplayer: true)
    }

    private func saveStash() {
        do {
            if devilutionXIsRunning() { throw CoreError(message: "Quit DevilutionX first.") }
            let s = FileManager.default.fileExists(atPath: stashURL.path)
                ? try SaveFile(url: stashURL) : try SaveFile.new(kind: .stash, destination: stashURL)
            if let stashSP { try s.setStashGold(stashSP, multiplayer: false) }
            if let stashMP { try s.setStashGold(stashMP, multiplayer: true) }
            try s.write(to: stashURL, backupDirectory: Paths.backupFolder(for: stashURL))
            stashMessage = "Stash saved."
        } catch { stashMessage = error.localizedDescription }
    }

    // MARK: ini options

    private var iniBox: some View {
        GroupBox("Game options (diablo.ini)") {
            VStack(alignment: .leading, spacing: 6) {
                iniToggle("Always see monster health", key: "Enemy Health Bar")
                iniToggle("Show monster type", key: "Show Monster Type")
                iniToggle("Shrine protection (crippling shrines can't be clicked)", key: "Disable Crippling Shrines")
                Text("These are DevilutionX's own settings, also in its Settings menu.").font(.caption).foregroundStyle(.secondary)
                if let e = ini.error { Text(e).font(.caption).foregroundStyle(.red) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func iniToggle(_ label: String, key: String) -> some View {
        Toggle(label, isOn: Binding(get: { ini.bool(section: "Game", key: key) }, set: { ini.set(section: "Game", key: key, $0) }))
    }
}

/// Minimal editor for DevilutionX's diablo.ini: changes one key, keeps every other line as it is, backs up first.
@MainActor
@Observable
final class IniFile {
    let url: URL
    private var lines: [String] = []
    var error: String?

    init(url: URL) {
        self.url = url
        lines = (try? String(contentsOf: url, encoding: .utf8))?.components(separatedBy: "\n") ?? []
    }

    private func find(section: String, key: String) -> (sectionLine: Int?, keyLine: Int?) {
        var current: String?
        var sectionLine: Int?
        for (i, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("["), line.hasSuffix("]") {
                current = String(line.dropFirst().dropLast())
                if current == section { sectionLine = i }
            } else if current == section, let eq = line.firstIndex(of: "="),
                      line[..<eq].trimmingCharacters(in: .whitespaces) == key {
                return (sectionLine, i)
            }
        }
        return (sectionLine, nil)
    }

    func bool(section: String, key: String) -> Bool {
        guard let i = find(section: section, key: key).keyLine, let eq = lines[i].firstIndex(of: "=") else { return false }
        return lines[i][lines[i].index(after: eq)...].trimmingCharacters(in: .whitespaces) == "1"
    }

    func set(section: String, key: String, _ value: Bool) {
        if devilutionXIsRunning() { error = "Quit DevilutionX first: it rewrites diablo.ini when it exits."; return }
        let entry = "\(key) = \(value ? 1 : 0)"
        let found = find(section: section, key: key)
        if let i = found.keyLine {
            lines[i] = entry
        } else if let s = found.sectionLine {
            lines.insert(entry, at: s + 1)
        } else {
            if let last = lines.last, !last.isEmpty { lines.append("") }
            lines += ["[\(section)]", entry]
        }
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: url.path) {
                let dir = Paths.backupRoot.appendingPathComponent("diablo.ini", isDirectory: true)
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
                try fm.copyItem(at: url, to: dir.appendingPathComponent("diablo.ini.\(stamp).bak"))
            }
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
