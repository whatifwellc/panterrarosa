import CDvlCore
import SwiftUI
import UniformTypeIdentifiers

enum ItemSelection: Equatable {
    case body(BodySlot)
    case inv(Int)
    case belt(Int)
}

/// Pixels per inventory cell on screen (the game's cells are 28 px).
let CellPx: CGFloat = 42
let IconScale: CGFloat = CellPx / 28

/// What an item icon needs, computed outside any view body (engine calls never run inside `body`).
struct IconModel {
    let image: NSImage?
    let name: String
    let warn: Bool

    @MainActor
    init(_ ref: dvl_item_ref, hero: Hero, multiplayer: Bool) {
        let info = Engine.shared.describe(ref, hellfire: hero.isHellfire, multiplayer: multiplayer, heroClass: hero.heroClass)
        image = Engine.shared.icon(cursor: info.cursor)
        name = info.name
        warn = info.status == .droppedOnLoad || info.status == .mpInvalid
    }
}

struct InventoryView: View {
    @Bindable var document: HeroDocument
    @State private var selection: ItemSelection?
    @State private var error: String?
    @State private var importing = false
    @State private var exporting: ItemFileDocument?

    private var hero: Hero { document.hero }

    var body: some View {
        ScrollView([.vertical, .horizontal]) { content.padding() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
                importItems(result)
            }
            .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
                          document: exporting, contentType: .data, defaultFilename: exporting?.suggestedName) { _ in exporting = nil }
            .alert("Can't do that", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
    }

    /// The item with durability and charges restored if it was saved with none (max 0) although a fresh copy has
    /// some; nil if it needs no fix. The game turns a stored max durability of 0 into "1 left".
    private func restored(_ ref: dvl_item_ref) -> dvl_item_ref? {
        guard !ref.isEmpty else { return nil }
        let info = Engine.shared.describe(ref, hellfire: hero.isHellfire, multiplayer: document.multiplayer, heroClass: hero.heroClass)
        var r = ref
        var changed = false
        if r.max_durability == 0 && info.freshMaxDurability > 0 {
            r.max_durability = UInt8(clamping: info.freshMaxDurability); r.durability = r.max_durability; changed = true
        }
        if r.max_charges == 0 && info.freshMaxCharges > 0 {
            r.max_charges = UInt8(clamping: info.freshMaxCharges); r.charges = r.max_charges; changed = true
        }
        return changed ? r : nil
    }

    private var brokenCount: Int {
        (hero.body + Array(hero.inv.prefix(hero.numInv)) + hero.belt).filter { restored($0) != nil }.count
    }

    private func repairAllBroken() {
        var h = document.hero
        h.body = h.body.map { restored($0) ?? $0 }
        var inv = h.inv
        for i in 0..<h.numInv { inv[i] = restored(inv[i]) ?? inv[i] }
        h.inv = inv
        h.belt = h.belt.map { restored($0) ?? $0 }
        document.hero = h
        document.lastMessage = "Restored durability and charges. Save to keep it."
    }

    private var content: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 18) {
                if brokenCount > 0 {
                    HStack {
                        Label("\(brokenCount) item(s) were saved with no durability or charges, so the game treats them as nearly broken.",
                              systemImage: "wrench.and.screwdriver").foregroundStyle(.orange)
                        Button("Repair all") { repairAllBroken() }
                    }
                }
                equipment
                grid
                belt
                HStack {
                    Button("Auto Load Equipments") {
                        var h = document.hero
                        let n = h.autoEquip()
                        document.hero = h
                        document.lastMessage = n > 0 ? "Equipped \(n) item(s) from the inventory." : "Nothing to equip."
                    }
                    .help("Fills empty equipment slots with fitting items from the inventory, like the original trainer.")
                    Button("Import Item…") { importing = true }
                }
                if !Engine.shared.hasGameData {
                    Label("Without DIABDAT.MPQ there are no icons, and every item is treated as 1×1.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            ItemDetailPanel(document: document, selection: $selection, error: $error, exporting: $exporting)
                .frame(minWidth: 280, maxWidth: 360)
        }
    }

    // MARK: equipment

    private var equipment: some View {
        GroupBox("Equipment") {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 8) {
                    slot(.handLeft, w: 2, h: 3)
                    slot(.ringLeft, w: 1, h: 1)
                }
                VStack(spacing: 8) {
                    slot(.head, w: 2, h: 2)
                    slot(.chest, w: 2, h: 3)
                }
                VStack(spacing: 8) {
                    slot(.amulet, w: 1, h: 1)
                    slot(.handRight, w: 2, h: 3)
                    slot(.ringRight, w: 1, h: 1)
                }
            }
        }
    }

    private func slot(_ s: BodySlot, w: CGFloat, h: CGFloat) -> some View {
        let ref = hero.body[s.rawValue]
        return VStack(spacing: 2) {
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.75))
                if !ref.isEmpty {
                    let m = IconModel(ref, hero: hero, multiplayer: document.multiplayer)
                    GridItemView(image: m.image, name: m.name, warn: m.warn, selected: false)
                }
            }
            .frame(width: w * CellPx, height: h * CellPx)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(selection == .body(s) ? Color.accentColor : .gray.opacity(0.5),
                                                              lineWidth: selection == .body(s) ? 3 : 1))
            .onTapGesture { selection = ref.isEmpty ? nil : .body(s) }
            Text(s.label).font(.caption2).foregroundStyle(.secondary)
        }
    }

    // MARK: grid

    private var grid: some View {
        GroupBox("Inventory") {
            // Absolute layout: cells and items each in their own layer, positioned by centre in a fixed-size canvas.
            ZStack {
                ForEach(0..<(GridWidth * GridHeight), id: \.self) { cell in
                    Rectangle().fill(Color.black.opacity(0.75))
                        .overlay(Rectangle().stroke(Color.gray.opacity(0.35), lineWidth: 1))
                        .frame(width: CellPx, height: CellPx)
                        .contentShape(Rectangle())
                        .onTapGesture { tapCell(cell) }
                        .position(x: (CGFloat(cell % GridWidth) + 0.5) * CellPx, y: (CGFloat(cell / GridWidth) + 0.5) * CellPx)
                }
            }
            .frame(width: CGFloat(GridWidth) * CellPx, height: CGFloat(GridHeight) * CellPx)
            .overlay {
                ZStack {
                    ForEach(gridItems, id: \.key) { item in
                        GridItemView(image: item.image, name: item.name, warn: item.warn, selected: selection == .inv(item.index))
                            .frame(width: item.rect.width, height: item.rect.height)
                            .contentShape(Rectangle())
                            .onTapGesture { selection = .inv(item.index) }
                            .position(x: item.rect.midX, y: item.rect.midY)
                    }
                }
                .frame(width: CGFloat(GridWidth) * CellPx, height: CGFloat(GridHeight) * CellPx)
            }
            Text("Click an item to select it, then click an empty cell to move it there.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private struct GridItem { let key: String; let index: Int; let rect: CGRect; let image: NSImage?; let name: String; let warn: Bool }

    /// Every inventory item with its on-screen rectangle; the key changes when the item or its place changes.
    private var gridItems: [GridItem] {
        return (0..<hero.numInv).compactMap { (i: Int) -> GridItem? in
            guard let tl = hero.topLeftCell(ofItem: i) else { return nil }
            let size = hero.size(of: hero.inv[i])
            let rect = CGRect(x: CGFloat(tl % GridWidth) * CellPx, y: CGFloat(tl / GridWidth) * CellPx,
                              width: CGFloat(size.w) * CellPx, height: CGFloat(size.h) * CellPx)
            let info = Engine.shared.describe(hero.inv[i], hellfire: hero.isHellfire, multiplayer: document.multiplayer, heroClass: hero.heroClass)
            return GridItem(key: "\(i)-\(hero.inv[i].idx)-\(hero.inv[i].seed)-\(tl)", index: i, rect: rect,
                            image: Engine.shared.icon(cursor: info.cursor), name: info.name,
                            warn: info.status == .droppedOnLoad || info.status == .mpInvalid)
        }
    }

    private func tapCell(_ cell: Int) {
        if hero.itemIndex(atCell: cell) != nil { return }
        guard case let .inv(i) = selection else { selection = nil; return }
        var h = document.hero
        do {
            try h.moveInvItem(i, toTopLeft: cell)
            document.hero = h
            selection = .inv(h.numInv - 1) // moved items go to the end of the list
        } catch { self.error = error.localizedDescription }
    }

    // MARK: belt

    private var belt: some View {
        GroupBox("Belt") {
            HStack(spacing: 4) {
                ForEach(0..<Int(DVL_NUM_BELT), id: \.self) { i in
                    let ref = hero.belt[i]
                    ZStack {
                        Rectangle().fill(Color.black.opacity(0.75))
                        if !ref.isEmpty {
                    let m = IconModel(ref, hero: hero, multiplayer: document.multiplayer)
                    GridItemView(image: m.image, name: m.name, warn: m.warn, selected: false)
                }
                        Text("\(i + 1)").font(.caption2).foregroundStyle(.white.opacity(0.6))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(2)
                    }
                    .frame(width: CellPx, height: CellPx)
                    .overlay(Rectangle().stroke(selection == .belt(i) ? Color.accentColor : .gray.opacity(0.5), lineWidth: selection == .belt(i) ? 3 : 1))
                    .onTapGesture { tapBelt(i) }
                }
            }
        }
    }

    private func tapBelt(_ i: Int) {
        let ref = hero.belt[i]
        if !ref.isEmpty { selection = .belt(i); return }
        // Move a selected inventory potion/scroll into an empty belt slot.
        guard case let .inv(idx) = selection else { selection = nil; return }
        var h = document.hero
        let item = h.inv[idx]
        guard h.canGoInBelt(item) else { error = "Only 1×1 usable items (potions, scrolls) go in the belt."; return }
        h.removeInvItem(idx)
        var b = h.belt
        b[i] = item
        h.belt = b
        document.hero = h
        selection = .belt(i)
    }

    // MARK: import

    private func importItems(_ result: Result<[URL], Error>) {
        guard case let .success(urls) = result else { return }
        var h = document.hero
        var messages: [String] = []
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let (ref, note) = try ItemFiles.read(data, heroIsHellfire: h.isHellfire)
                guard let spot = h.firstFreeSpot(for: ref) else { throw InvError(message: "No room in the inventory.") }
                try h.place(ref, atTopLeft: spot)
                let info = Engine.shared.describe(ref, hellfire: h.isHellfire, multiplayer: document.multiplayer, heroClass: h.heroClass)
                messages.append("\(info.name)\(note.map { " (\($0))" } ?? "")")
            } catch {
                messages.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        document.hero = h
        document.lastMessage = "Imported: " + messages.joined(separator: "; ")
    }
}

struct ItemDetailPanel: View {
    @Bindable var document: HeroDocument
    @Binding var selection: ItemSelection?
    @Binding var error: String?
    @Binding var exporting: ItemFileDocument?

    private var ref: dvl_item_ref? {
        switch selection {
        case let .body(s): document.hero.body[s.rawValue]
        case let .inv(i) where i < document.hero.numInv: document.hero.inv[i]
        case let .belt(i): document.hero.belt[i]
        default: nil
        }
    }

    var body: some View {
        GroupBox("Item") {
            if let ref, !ref.isEmpty {
                let info = Engine.shared.describe(ref, hellfire: document.hero.isHellfire, multiplayer: document.multiplayer,
                                                  heroClass: document.hero.heroClass)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(info.name).font(.title3.bold()).foregroundStyle(Color(nsColor: info.nameColor))
                        if info.name != info.baseName { Text(info.baseName).foregroundStyle(.secondary) }
                        statusLine(info)
                        Divider()
                        if info.maxDam > 0 { Text("Damage: \(info.minDam)–\(info.maxDam)") }
                        if info.armor > 0 { Text("Armor: \(info.armor)") }
                        if info.maxDurability > 0 {
                            Text(info.maxDurability == 255 ? "Indestructible" : "Durability: \(info.durability)/\(info.maxDurability)")
                        } else if info.freshMaxDurability > 0 {
                            Text("Durability: none saved (the game will give it 1). Repair fixes it.").foregroundStyle(.orange)
                        }
                        if info.maxCharges > 0 { Text("Charges: \(info.charges)/\(info.maxCharges)") }
                        ForEach(info.lines, id: \.self) { Text($0).foregroundStyle(.blue) }
                        if info.reqStr + info.reqMag + info.reqDex > 0 {
                            Text("Requires: " + [info.reqStr > 0 ? "\(info.reqStr) Str" : nil, info.reqMag > 0 ? "\(info.reqMag) Mag" : nil,
                                                 info.reqDex > 0 ? "\(info.reqDex) Dex" : nil].compactMap { $0 }.joined(separator: ", "))
                                .foregroundStyle(.secondary)
                        }
                        Text("Item level \(info.itemLevel) · seed \(ref.seed) · flags 0x\(String(ref.create_info, radix: 16))")
                            .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                        Divider()
                        actions(ref, info)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text("Select an item.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 200)
            }
        }
    }

    @ViewBuilder private func statusLine(_ info: ItemInfo) -> some View {
        switch info.status {
        case .ok: Label("Genuine: the game regenerates it exactly.", systemImage: "checkmark.seal").font(.caption).foregroundStyle(.green)
        case .droppedOnLoad: Label("The game will delete this item on load.", systemImage: "trash").font(.caption).foregroundStyle(.red)
        case .mpInvalid: Label("Co-op players will refuse it, and it's disabled in multiplayer.", systemImage: "exclamationmark.triangle")
            .font(.caption).foregroundStyle(.orange)
        case .empty: EmptyView()
        }
    }

    @ViewBuilder private func actions(_ ref: dvl_item_ref, _ info: ItemInfo) -> some View {
        let h = document.hero
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if case let .inv(i) = selection {
                    Button("Duplicate") { mutate { try $0.duplicateInvItem(i) } }
                    if h.invLoc(ref) != .unequipable && h.invLoc(ref) != .none {
                        Button("Equip") { mutate { try $0.equipFromInventory(i) }; selection = nil }
                    }
                }
                if case let .body(s) = selection {
                    Button("Unequip") { mutate { try $0.unequip(s) }; selection = nil }
                }
                if case let .belt(i) = selection {
                    Button("Duplicate") {
                        mutate { hero in
                            guard let free = (0..<Int(DVL_NUM_BELT)).first(where: { hero.belt[$0].isEmpty }) else { throw InvError(message: "The belt is full.") }
                            var b = hero.belt; b[free] = b[i]; hero.belt = b
                        }
                    }
                }
                Button("Remove", role: .destructive) { remove() }
            }
            HStack {
                Toggle("Identified", isOn: Binding(get: { ref.identified != 0 }, set: { on in update { $0.identified = on ? 1 : 0 } }))
                if info.freshMaxDurability > 0 && info.maxDurability != 255 {
                    Button("Repair") {
                        update {
                            if $0.max_durability == 0 { $0.max_durability = UInt8(clamping: info.freshMaxDurability) }
                            $0.durability = $0.max_durability
                        }
                    }
                }
                if info.freshMaxCharges > 0 {
                    Button("Recharge") {
                        update {
                            if $0.max_charges == 0 { $0.max_charges = UInt8(clamping: info.freshMaxCharges) }
                            $0.charges = $0.max_charges
                        }
                    }
                }
            }
            if document.unlocked && info.freshMaxDurability > 0 && info.maxDurability != 255 {
                Button("Make indestructible (unlocked)") { update { $0.max_durability = 255; $0.durability = 255 } }
                    .help("The game accepts max durability as stored; 255 means indestructible.")
            }
            Button("Export Item…") { exporting = ItemFileDocument(ref: ref, hellfire: h.isHellfire, name: info.name) }
        }
    }

    private func mutate(_ change: (inout Hero) throws -> Void) {
        var h = document.hero
        do { try change(&h); document.hero = h } catch { self.error = error.localizedDescription }
    }

    private func update(_ change: (inout dvl_item_ref) -> Void) {
        mutate { h in
            switch selection {
            case let .body(s): var b = h.body; change(&b[s.rawValue]); h.body = b
            case let .inv(i): var l = h.inv; change(&l[i]); h.inv = l
            case let .belt(i): var b = h.belt; change(&b[i]); h.belt = b
            case nil: break
            }
        }
    }

    private func remove() {
        mutate { h in
            switch selection {
            case let .body(s): h.clearBody(s)
            case let .inv(i): h.removeInvItem(i)
            case let .belt(i): h.clearBelt(i)
            case nil: break
            }
        }
        selection = nil
    }
}

func debugLog(_ s: String) {
    if ProcessInfo.processInfo.environment["DVL_DEBUG"] != nil { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }
}

/// One inventory-grid item: its icon scaled to the cell size, with a selection tint.
struct GridItemView: View {
    let image: NSImage?
    let name: String
    let warn: Bool
    let selected: Bool

    var body: some View {
        ZStack {
            Rectangle().fill(Color.blue.opacity(selected ? 0.35 : 0.08))
            if let image {
                Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
            } else {
                Text(name).font(.system(size: 9)).multilineTextAlignment(.center).padding(2)
            }
            if warn {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
        .overlay(Rectangle().stroke(selected ? Color.accentColor : .clear, lineWidth: 3))
        .help(name)
    }
}
