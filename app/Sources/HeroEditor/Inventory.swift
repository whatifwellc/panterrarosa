// Inventory operations on a Hero, mirroring the engine's rules (inv.cpp / player.cpp).
import CDvlCore
import Foundation

enum InvLoc: Int { case none = 0, oneHand, twoHand, armor, helm, ring, amulet, unequipable, belt }

enum BodySlot: Int, CaseIterable {
    case head = 0, ringLeft, ringRight, amulet, handLeft, handRight, chest
    var label: String {
        switch self {
        case .head: "Head"
        case .ringLeft: "Left ring"
        case .ringRight: "Right ring"
        case .amulet: "Amulet"
        case .handLeft: "Left hand"
        case .handRight: "Right hand"
        case .chest: "Chest"
        }
    }
    func accepts(_ loc: InvLoc) -> Bool {
        switch self {
        case .head: loc == .helm
        case .ringLeft, .ringRight: loc == .ring
        case .amulet: loc == .amulet
        case .handLeft, .handRight: loc == .oneHand || loc == .twoHand
        case .chest: loc == .armor
        }
    }
}

struct InvError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

let GridWidth = 10, GridHeight = 4

@MainActor
extension Hero {
    func size(of ref: dvl_item_ref) -> (w: Int, h: Int) { Engine.shared.invSize(ref) ?? (1, 1) }

    /// List index (0-based) of the item covering a cell, if any.
    func itemIndex(atCell cell: Int) -> Int? {
        let v = Int(invGrid[cell])
        return v == 0 ? nil : abs(v) - 1
    }

    /// Top-left cell of an inventory item (the grid stores its bottom-left cell as positive).
    func topLeftCell(ofItem index: Int) -> Int? {
        let grid = invGrid
        guard let bottomLeft = grid.firstIndex(of: Int8(index + 1)) else { return nil }
        let h = size(of: inv[index]).h
        return bottomLeft - (h - 1) * GridWidth
    }

    func fits(_ ref: dvl_item_ref, atTopLeft cell: Int, ignoring: Int? = nil) -> Bool {
        let (w, h) = size(of: ref)
        let x = cell % GridWidth, y = cell / GridWidth
        guard x + w <= GridWidth, y + h <= GridHeight else { return false }
        for dy in 0..<h {
            for dx in 0..<w {
                if let other = itemIndex(atCell: (y + dy) * GridWidth + x + dx), other != ignoring { return false }
            }
        }
        return true
    }

    func firstFreeSpot(for ref: dvl_item_ref) -> Int? {
        // Column-major like the game's auto-placement for tall items, row-major otherwise.
        let (_, h) = size(of: ref)
        let cells = h > 1 ? (0..<GridWidth).flatMap { x in (0..<GridHeight).map { $0 * GridWidth + x } } : Array(0..<GridWidth * GridHeight)
        return cells.first { fits(ref, atTopLeft: $0) }
    }

    /// AddItemToInvGrid: bottom-left cell = +(index+1), other cells = -(index+1).
    mutating func place(_ ref: dvl_item_ref, atTopLeft cell: Int) throws {
        guard numInv < GridWidth * GridHeight else { throw InvError(message: "Inventory is full.") }
        guard fits(ref, atTopLeft: cell) else { throw InvError(message: "It doesn't fit there.") }
        let (w, h) = size(of: ref)
        var list = inv
        list[numInv] = ref
        inv = list
        var grid = invGrid
        let x = cell % GridWidth, y = cell / GridWidth
        let marker = Int8(numInv + 1)
        for dy in 0..<h {
            for dx in 0..<w {
                grid[(y + dy) * GridWidth + x + dx] = (dx == 0 && dy == h - 1) ? marker : -marker
            }
        }
        invGrid = grid
        numInv += 1
    }

    /// Player::RemoveInvItem: clear the cells, shift later items down, renumber the grid.
    @discardableResult
    mutating func removeInvItem(_ index: Int) -> dvl_item_ref {
        var list = inv
        let removed = list[index]
        var grid = invGrid.map { abs(Int($0)) - 1 == index ? Int8(0) : $0 }
        for i in index..<(numInv - 1) { list[i] = list[i + 1] }
        list[numInv - 1] = .empty
        grid = grid.map { v in
            let idx = abs(Int(v)) - 1
            guard v != 0, idx > index else { return v }
            return v > 0 ? v - 1 : v + 1
        }
        inv = list
        invGrid = grid
        numInv -= 1
        return removed
    }

    mutating func moveInvItem(_ index: Int, toTopLeft cell: Int) throws {
        let ref = inv[index]
        guard fits(ref, atTopLeft: cell, ignoring: index) else { throw InvError(message: "It doesn't fit there.") }
        removeInvItem(index)
        try place(ref, atTopLeft: cell)
    }

    mutating func duplicateInvItem(_ index: Int) throws {
        var copy = inv[index]
        if isGold(copy) { copy.seed = UInt32.random(in: 1...UInt32.max) } // VerifyGoldSeeds would re-roll duplicates anyway
        guard let spot = firstFreeSpot(for: copy) else { throw InvError(message: "No room for a copy.") }
        try place(copy, atTopLeft: spot)
    }

    func isGold(_ ref: dvl_item_ref) -> Bool {
        Engine.shared.baseItems.first { $0.id == Int(ref.idx) }?.type == 11 // ItemType::Gold
    }

    /// The trainer's "Change all gold slots to 5000": a 5000-gold pile in every empty cell.
    mutating func fillEmptyCellsWithGold(amount: Int = 5000) -> Int {
        guard let goldIdx = Engine.shared.baseItems.first(where: { $0.type == 11 })?.id else { return 0 }
        var added = 0
        for cell in 0..<(GridWidth * GridHeight) where itemIndex(atCell: cell) == nil {
            var gold = dvl_item_ref.empty
            gold.idx = Int32(goldIdx)
            gold.seed = UInt32.random(in: 1...UInt32.max)
            gold.gold_value = UInt16(amount)
            gold.dw_buff = isHellfire ? 1 : 0 // CF_HELLFIRE, as the game sets it on a Hellfire hero's items
            if (try? place(gold, atTopLeft: cell)) != nil { added += 1 }
        }
        return added
    }

    // MARK: equipment and belt

    func invLoc(_ ref: dvl_item_ref) -> InvLoc {
        InvLoc(rawValue: Engine.shared.baseItems.first { $0.id == Int(ref.idx) }?.equipLoc ?? 0) ?? .none
    }

    mutating func equipFromInventory(_ index: Int) throws {
        let ref = inv[index]
        let loc = invLoc(ref)
        let slots = BodySlot.allCases.filter { $0.accepts(loc) }
        guard let slot = slots.first(where: { body[$0.rawValue].isEmpty }) ?? slots.first else {
            throw InvError(message: "That item can't be equipped.")
        }
        removeInvItem(index)
        let previous = body[slot.rawValue]
        var b = body
        b[slot.rawValue] = ref
        body = b
        if !previous.isEmpty, let spot = firstFreeSpot(for: previous) { try place(previous, atTopLeft: spot) }
    }

    mutating func unequip(_ slot: BodySlot) throws {
        let ref = body[slot.rawValue]
        guard !ref.isEmpty else { return }
        guard let spot = firstFreeSpot(for: ref) else { throw InvError(message: "No room in the inventory.") }
        var b = body
        b[slot.rawValue] = .empty
        body = b
        try place(ref, atTopLeft: spot)
    }

    mutating func clearBody(_ slot: BodySlot) { var b = body; b[slot.rawValue] = .empty; body = b }
    mutating func clearBelt(_ i: Int) { var b = belt; b[i] = .empty; belt = b }

    /// Belt items must be 1x1, usable, and not gold (UnPackNetPlayer checks the same).
    func canGoInBelt(_ ref: dvl_item_ref) -> Bool {
        let s = size(of: ref)
        return s.w == 1 && s.h == 1 && !isGold(ref) && invLoc(ref) == .unequipable
            && Engine.shared.baseItems.first { $0.id == Int(ref.idx) }?.type == 0 // Misc
    }

    /// Auto Load Equipments: fill empty body slots with the first fitting item from the inventory.
    mutating func autoEquip() -> Int {
        var equipped = 0
        for slot in BodySlot.allCases where body[slot.rawValue].isEmpty {
            if let i = (0..<numInv).first(where: { slot.accepts(invLoc(inv[$0])) }) {
                let ref = removeInvItem(i)
                var b = body
                b[slot.rawValue] = ref
                body = b
                equipped += 1
            }
        }
        return equipped
    }
}
