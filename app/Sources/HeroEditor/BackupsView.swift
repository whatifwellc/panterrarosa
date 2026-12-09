// Save / Restore: clone a hero to a file, restore it into any slot, read old .CHA files, and restore backups.
import CDvlCore
import SwiftUI

struct BackupsView: View {
    @Bindable var document: HeroDocument
    @Environment(Library.self) private var library
    @State private var exporting: DataDocument?
    @State private var importingHero = false
    @State private var importingCha = false
    @State private var pendingRestore: Data?
    @State private var restoreKind = SaveKind.single
    @State private var restoreSlot = 0
    @State private var message: String?
    @State private var confirmBackup: URL?

    private var backups: [URL] {
        let dir = Paths.backupFolder(for: document.entry.url)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension == "bak" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("Character Backup and Restore") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Button("Save character to a file…") {
                                exporting = DataDocument(data: HeroFiles.export(document.file))
                            }
                            Text("Exports this hero (as saved on disk) to a .dvlhero file.").foregroundStyle(.secondary)
                        }
                        HStack {
                            Button("Restore character from a file…") { importingHero = true }
                            Text("Puts an exported hero into any slot, single player or multiplayer.").foregroundStyle(.secondary)
                        }
                        HStack {
                            Button("Load an old trainer .CHA into this hero…") { importingCha = true }
                            Text("Takes name, class, stats, spells and items from a 1990s .CHA; the game regenerates the items.")
                                .foregroundStyle(.secondary)
                        }
                        if let message { Text(message).font(.caption) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let data = pendingRestore { restorePanel(data) }
                GroupBox("Backups of this hero") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Made automatically before every write. Folder: \(Paths.backupFolder(for: document.entry.url).path)")
                            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        if backups.isEmpty { Text("None yet.").foregroundStyle(.secondary) }
                        ForEach(backups, id: \.self) { url in
                            HStack {
                                Text(url.lastPathComponent).font(.body.monospaced())
                                Spacer()
                                Button("Restore") { confirmBackup = url }
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }), document: exporting,
                      contentType: .data, defaultFilename: "\(document.hero.name).dvlhero") { result in
            if case .success = result { message = "Exported." }
            exporting = nil
        }
        .fileImporter(isPresented: $importingHero, allowedContentTypes: [.data]) { result in
            guard case let .success(url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let (kind, _) = try HeroFiles.parse(data)
                restoreKind = kind == .stash ? .single : kind
                restoreSlot = library.firstFreeSlot(kind: restoreKind, in: document.entry.folder)
                pendingRestore = data
            } catch { message = error.localizedDescription }
        }
        .fileImporter(isPresented: $importingCha, allowedContentTypes: [.data]) { result in
            guard case let .success(url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            importCha(url)
        }
        .confirmationDialog("Restore this backup?", isPresented: Binding(get: { confirmBackup != nil }, set: { if !$0 { confirmBackup = nil } })) {
            Button("Restore") { if let url = confirmBackup { restoreBackup(url) } }
        } message: {
            Text("The current file is backed up first, so this can be undone.")
        }
    }

    private func restorePanel(_ data: Data) -> some View {
        GroupBox("Restore into a slot") {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Kind", selection: $restoreKind) {
                    Text("Single player").tag(SaveKind.single)
                    Text("Multiplayer").tag(SaveKind.multi)
                }
                .pickerStyle(.segmented)
                .onChange(of: restoreKind) { _, k in restoreSlot = library.firstFreeSlot(kind: k, in: document.entry.folder) }
                Stepper("Slot \(restoreSlot)", value: $restoreSlot, in: 0...98)
                let dest = library.url(kind: restoreKind, slot: restoreSlot, in: document.entry.folder)
                if let existing = library.heroes.first(where: { $0.url == dest }) {
                    Label("Replaces \(existing.name) (level \(existing.level)); it's backed up first.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                if restoreKind == .multi {
                    Text("Into multiplayer only the hero is kept (no saved game or levels).").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Restore") {
                        do {
                            if devilutionXIsRunning() { throw CoreError(message: "Quit DevilutionX first.") }
                            let backup = try HeroFiles.restore(data, as: restoreKind, to: dest)
                            message = "Restored to \(dest.lastPathComponent)." + (backup.map { " Previous file backed up: \(($0 as NSString).lastPathComponent)" } ?? "")
                            pendingRestore = nil
                            library.refresh()
                        } catch { message = error.localizedDescription }
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Cancel") { pendingRestore = nil }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func importCha(_ url: URL) {
        do {
            let data = try Data(contentsOf: url)
            var legacy = dvl_hero()
            try data.withUnsafeBytes { buf in
                _ = try check(dvl_legacy_cha_read(buf.bindMemory(to: UInt8.self).baseAddress, data.count, &legacy))
            }
            let old = Hero(raw: legacy)
            var h = document.hero
            h.name = old.name
            h.heroClass = old.heroClass
            if let c = Engine.shared.classes.first(where: { $0.id == old.heroClass }) {
                h.baseStr = min(old.baseStr, c.max.str); h.baseMag = min(old.baseMag, c.max.mag)
                h.baseDex = min(old.baseDex, c.max.dex); h.baseVit = min(old.baseVit, c.max.vit)
            }
            h.level = min(max(old.level, 1), Engine.shared.maxLevel)
            h.experience = min(old.experience, Engine.shared.expForLevel(h.level) - 1)
            h.statPoints = old.statPoints
            h.spellLevels = old.spellLevels.map { min($0, 15) }
            h.raw.known_spells = old.raw.known_spells
            h.body = old.body
            h.inv = old.inv
            h.invGrid = old.invGrid
            h.numInv = old.numInv
            h.belt = old.belt
            h.recomputeLifeAndMana()
            document.hero = h
            message = "Loaded \(old.name) from the .CHA. Check the warnings at the top, then press Save."
        } catch { message = error.localizedDescription }
    }

    private func restoreBackup(_ url: URL) {
        do {
            if devilutionXIsRunning() { throw CoreError(message: "Quit DevilutionX first.") }
            let backup = try SaveFile(url: url)
            let previous = try backup.write(to: document.entry.url, backupDirectory: Paths.backupFolder(for: document.entry.url))
            try document.reload()
            message = "Backup restored." + (previous.map { " The replaced file was backed up as \(($0 as NSString).lastPathComponent)." } ?? "")
            library.refresh()
        } catch { message = error.localizedDescription }
    }
}
