import AppKit
import CDvlCore
import SwiftUI

@main
enum Main {
    static func main() {
        // The engine's item generator uses global state, so seed searches run in separate processes:
        // this same executable started with --forge-worker.
        if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "--forge-worker" {
            exit(ForgeWorker.run(Array(CommandLine.arguments.dropFirst(2))))
        }
        HeroEditorApp.main()
    }
}

struct HeroEditorApp: App {
    @State private var library = Library()

    var body: some Scene {
        WindowGroup("PanterraRosa Ultimate Game Trainer") {
            ContentView()
                .environment(library)
                .frame(minWidth: 1000, minHeight: 680)
                .task { library.start() }
        }
        .windowToolbarStyle(.unified)
    }
}

struct ContentView: View {
    @Environment(Library.self) private var library
    @State private var selection: URL?
    @State private var document: HeroDocument?
    @State private var openError: String?

    var body: some View {
        NavigationSplitView {
            HeroListView(selection: $selection)
                .navigationSplitViewColumnWidth(min: 230, ideal: 260)
        } detail: {
            if let error = library.startupError {
                ContentUnavailableView("Can't start", systemImage: "exclamationmark.triangle", description: Text(error))
            } else if let document {
                HeroDetailView(document: document)
                    .id(document.entry.url)
            } else if let openError {
                ContentUnavailableView("Can't open this hero", systemImage: "exclamationmark.triangle", description: Text(openError))
            } else {
                VStack {
                    BannerView()
                    ContentUnavailableView("Pick a hero", systemImage: "person.crop.square",
                                           description: Text("Heroes from " + library.folders.map(\.url.path).joined(separator: ", ")))
                }
            }
        }
        .onChange(of: selection) { _, url in open(url) }
        .onChange(of: library.heroes) { _, heroes in
            // Testing aid: DVL_AUTOSELECT=1 opens the first hero (used with DVL_SAVE_DIR).
            if selection == nil, ProcessInfo.processInfo.environment["DVL_AUTOSELECT"] != nil { selection = heroes.first?.url }
        }
    }

    private func open(_ url: URL?) {
        openError = nil
        guard let url, let entry = library.heroes.first(where: { $0.url == url }) else { document = nil; return }
        do {
            document = try HeroDocument(entry: entry)
        } catch {
            document = nil
            openError = error.localizedDescription
        }
    }
}

struct HeroListView: View {
    @Environment(Library.self) private var library
    @Binding var selection: URL?

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a folder that holds DevilutionX saves (single_0.sv, multi_0.sv, ...)"
        panel.prompt = "Add"
        if panel.runModal() == .OK, let url = panel.url { library.addFolder(url) }
    }

    var body: some View {
        List(selection: $selection) {
            // With heroes in more than one folder, each section names its folder.
            let showFolder = Set(library.heroes.map(\.folder)).count > 1
            ForEach(library.folders) { folder in
            ForEach([SaveKind.single, .multi, .spawnSingle, .spawnMulti], id: \.self) { kind in
                let heroes = library.heroes.filter { $0.kind == kind && $0.folder == folder }
                if !heroes.isEmpty {
                    Section(showFolder ? "\(folder.name) · \(kind.label)" : kind.label) {
                        ForEach(heroes) { hero in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(hero.name.isEmpty ? "(no name)" : hero.name).font(.headline)
                                Text("Level \(hero.level) \(Engine.shared.className(hero.heroClass))"
                                     + (hero.hellfire ? " · Hellfire" : "") + (hero.hasGame ? " · saved game" : ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .tag(hero.url)
                            .help(hero.url.path)
                            .contextMenu {
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([hero.url]) }
                                if folder.removable {
                                    Button("Remove \"\(folder.name)\" from the list") { library.removeFolder(folder) }
                                }
                            }
                        }
                    }
                }
            }
            }
            if !library.unreadable.isEmpty {
                Section("Couldn't read") {
                    ForEach(library.unreadable, id: \.0) { url, reason in
                        Text(url.lastPathComponent).help(reason).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .overlay {
            if library.heroes.isEmpty && library.startupError == nil {
                ContentUnavailableView("No heroes yet", systemImage: "folder",
                                       description: Text("Create a hero in DevilutionX, then press Refresh."))
            }
        }
        .toolbar {
            ToolbarItem {
                Button("Add Save Folder…", systemImage: "folder.badge.plus") { addFolder() }
                    .help("Also list heroes from another folder of DevilutionX saves")
            }
            ToolbarItem {
                Button("Refresh", systemImage: "arrow.clockwise") { library.refresh() }
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 6) {
                Image(systemName: Engine.shared.hasGameData ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .foregroundStyle(Engine.shared.hasGameData ? .green : .orange)
                Text(Engine.shared.hasGameData
                     ? "Game data loaded" + (Engine.shared.hasHellfireData ? " (with Hellfire)" : "")
                     : "No DIABDAT.MPQ: no icons or co-op check")
                    .font(.caption)
                Spacer()
            }
            .padding(8)
        }
    }
}

/// The 1990s-style banner across the top of the window (app/art). Hidden when the image isn't bundled.
struct BannerView: View {
    var body: some View {
        if let image = NSImage(named: "banner") {
            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .frame(maxWidth: 900)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(white: 0.35), lineWidth: 1))
                .padding(.horizontal).padding(.top, 8)
                .accessibilityLabel("PanterraRosa's Ultimate Game Trainer")
        }
    }
}

struct HeroDetailView: View {
    @Bindable var document: HeroDocument
    @Environment(Library.self) private var library
    @State private var tab = ProcessInfo.processInfo.environment["DVL_TAB"] ?? "character"
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            BannerView()
            HeaderBar(document: document)
            TabView(selection: $tab) {
                CharacterView(document: document).tabItem { Text("Character") }.tag("character")
                InventoryView(document: document).tabItem { Text("Inventory") }.tag("inventory")
                ForgeView(document: document).tabItem { Text("Item Forge") }.tag("forge")
                SpecialView(document: document).tabItem { Text("Special") }.tag("special")
                BackupsView(document: document).tabItem { Text("Save / Restore") }.tag("backups")
            }
            .padding()
        }
        .navigationTitle(document.hero.name)
        .navigationSubtitle("\(document.kind.label) · slot \(document.entry.slot)")
        .toolbar {
            ToolbarItemGroup {
                Toggle(isOn: $document.unlocked) { Label("Unlocked", systemImage: document.unlocked ? "lock.open" : "lock") }
                    .help("Allow values outside the game's legal limits. The game may clamp them, and co-op players may refuse the hero.")
                Button("Revert", systemImage: "arrow.uturn.backward") { document.revert() }
                    .disabled(!document.hasEdits)
                Button("Save", systemImage: "square.and.arrow.down") {
                    do { try document.save(); library.refresh() } catch { self.error = error.localizedDescription }
                }
                .keyboardShortcut("s")
                .disabled(!document.hasEdits)
            }
        }
        .alert("Not saved", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }
}

/// Status strip: what the game will do with the edits.
struct HeaderBar: View {
    let document: HeroDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if document.editsGameFile {
                Label("This hero has a saved game. Edits are written to both the hero and the saved game (Load Game uses the saved game).",
                      systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message = document.lastMessage {
                Label(message, systemImage: "checkmark.circle").font(.caption).foregroundStyle(.green)
            }
            ForEach(document.warnings.prefix(5), id: \.self) { w in
                Label(w, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
            }
            if document.warnings.count > 5 {
                Label("…and \(document.warnings.count - 5) more changes the game will make on load.", systemImage: "ellipsis.circle")
                    .font(.caption).foregroundStyle(.orange)
                    .help(document.warnings.dropFirst(5).joined(separator: "\n"))
            }
            if document.multiplayer, let d = document.derived {
                switch d.coopJoin {
                case 1: Label("Co-op: other players will accept this hero.", systemImage: "person.2.fill").font(.caption).foregroundStyle(.green)
                case -1: Label("Co-op check needs DIABDAT.MPQ.", systemImage: "person.2").font(.caption).foregroundStyle(.secondary)
                default: EmptyView()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .padding(.top, 8)
    }
}
