// Item and hero export/import files.
import CDvlCore
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Single items. Our format stores only what the engine needs to regenerate the item, never its stats:
///   "DVXITEM1" | u8 hellfire | i32 idx | u16 create_info | u32 seed | u32 dw_buff |
///   u8 identified, durability, max_durability, charges, max_charges | u16 gold | 19 raw pack bytes (ears)
/// Old trainer .ITM files (docs/FORMAT.md Appendix F) are read too.
enum ItemFiles {
    static let magic = Data("DVXITEM1".utf8)

    static func write(_ ref: dvl_item_ref, hellfire: Bool) -> Data {
        var d = magic
        func put<T>(_ v: T) { withUnsafeBytes(of: v) { d.append(contentsOf: $0) } }
        put(UInt8(hellfire ? 1 : 0))
        put(ref.idx); put(ref.create_info); put(ref.seed); put(ref.dw_buff)
        put(ref.identified); put(ref.durability); put(ref.max_durability); put(ref.charges); put(ref.max_charges)
        put(ref.gold_value)
        withUnsafeBytes(of: ref.raw) { d.append(contentsOf: $0) }
        return d
    }

    @MainActor
    static func read(_ data: Data, heroIsHellfire: Bool) throws -> (dvl_item_ref, String?) {
        if data.starts(with: magic) {
            var ref = dvl_item_ref.empty
            var pos = magic.count
            func get<T>(_: T.Type) throws -> T {
                guard pos + MemoryLayout<T>.size <= data.count else { throw CoreError(message: "Item file is truncated.") }
                defer { pos += MemoryLayout<T>.size }
                return data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: pos, as: T.self) }
            }
            let fileHellfire = try get(UInt8.self) != 0
            ref.idx = try get(Int32.self); ref.create_info = try get(UInt16.self); ref.seed = try get(UInt32.self)
            ref.dw_buff = try get(UInt32.self)
            ref.identified = try get(UInt8.self); ref.durability = try get(UInt8.self); ref.max_durability = try get(UInt8.self)
            ref.charges = try get(UInt8.self); ref.max_charges = try get(UInt8.self); ref.gold_value = try get(UInt16.self)
            guard pos + 19 <= data.count else { throw CoreError(message: "Item file is truncated.") }
            withUnsafeMutableBytes(of: &ref.raw) { $0.copyBytes(from: data[(data.startIndex + pos)..<(data.startIndex + pos + 19)]) }
            let note = fileHellfire && !heroIsHellfire ? "Hellfire item: a Diablo-mode hero may lose it" : nil
            return (ref, note)
        }
        // Legacy trainer item.
        var ref = dvl_item_ref()
        var name = [CChar](repeating: 0, count: Int(DVL_ITEM_NAME_LEN))
        var matches: Int32 = 0
        try data.withUnsafeBytes { buf in
            try check(dvl_legacy_itm_read(buf.bindMemory(to: UInt8.self).baseAddress, data.count, &ref, &name, &matches))
        }
        let note: String
        switch matches {
        case 1: note = "old .ITM, genuine"
        case 2: note = "old .ITM, genuine multiplayer shop item"
        default: note = "old .ITM was hacked: the game regenerates it from its seed instead"
        }
        return (ref, note)
    }
}

struct ItemFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    let data: Data
    let suggestedName: String

    init(ref: dvl_item_ref, hellfire: Bool, name: String) {
        data = ItemFiles.write(ref, hellfire: hellfire)
        suggestedName = name.replacingOccurrences(of: "/", with: "-") + ".dvlitem"
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
        suggestedName = "item.dvlitem"
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Whole heroes ("clone"). The decoded files of the save, so it can be restored into any slot:
///   "DVXCHAR1" | u8 kind | u32 count | { u8 nameLen, name, u32 size, bytes }*
enum HeroFiles {
    static let magic = Data("DVXCHAR1".utf8)
    /// Files that belong to the hero itself; level files and the game state only make sense for single player.
    static let heroOnly = ["hero", "heroitems", "hotkeys"]
    static let singlePlayerExtras = ["game", "levelseeds", "additionalMissiles"]
        + (0..<25).flatMap { i in ["perml", "perms"].map { $0 + String(format: "%02d", i) } }

    @MainActor
    static func export(_ save: SaveFile) -> Data {
        var d = magic
        d.append(UInt8(save.kind.rawValue))
        let names = (heroOnly + singlePlayerExtras).filter { save.file($0) != nil }
        withUnsafeBytes(of: UInt32(names.count)) { d.append(contentsOf: $0) }
        for name in names {
            let bytes = save.file(name)!
            d.append(UInt8(name.utf8.count))
            d.append(contentsOf: name.utf8)
            withUnsafeBytes(of: UInt32(bytes.count)) { d.append(contentsOf: $0) }
            d.append(bytes)
        }
        return d
    }

    static func parse(_ data: Data) throws -> (kind: SaveKind, files: [(String, Data)]) {
        guard data.starts(with: magic), data.count > magic.count + 5 else { throw CoreError(message: "Not a DVXCHAR1 hero file.") }
        var pos = data.startIndex + magic.count
        guard let kind = SaveKind(rawValue: Int32(data[pos])) else { throw CoreError(message: "Unknown save kind in hero file.") }
        pos += 1
        func u32() throws -> Int {
            guard pos + 4 <= data.endIndex else { throw CoreError(message: "Hero file is truncated.") }
            defer { pos += 4 }
            return Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: pos - data.startIndex, as: UInt32.self) })
        }
        let count = try u32()
        var files: [(String, Data)] = []
        for _ in 0..<count {
            guard pos < data.endIndex else { throw CoreError(message: "Hero file is truncated.") }
            let n = Int(data[pos]); pos += 1
            guard pos + n <= data.endIndex else { throw CoreError(message: "Hero file is truncated.") }
            let name = String(decoding: data[pos..<(pos + n)], as: UTF8.self); pos += n
            let size = try u32()
            guard pos + size <= data.endIndex else { throw CoreError(message: "Hero file is truncated.") }
            files.append((name, data[pos..<(pos + size)]))
            pos += size
        }
        return (kind, files)
    }

    /// Restores an exported hero into a slot. Into a multiplayer slot only the hero's own files are kept.
    @MainActor
    static func restore(_ data: Data, as kind: SaveKind, to dest: URL) throws -> String? {
        let (_, files) = try parse(data)
        let save = try SaveFile.new(kind: kind, destination: dest)
        for (name, bytes) in files where heroOnly.contains(name) || kind.isSinglePlayer {
            try save.setFile(name, bytes)
        }
        guard save.file("hero") != nil else { throw CoreError(message: "The hero file has no hero in it.") }
        return try save.write(to: dest, backupDirectory: Paths.backupFolder(for: dest))
    }
}

struct DataDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
