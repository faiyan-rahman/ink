import Foundation

/// Die eigenen Sticker, auf allen Geräten gleich.
public struct StickerLibrary: Codable, Equatable, Sendable {
    public struct Item: Codable, Hashable, Identifiable, Sendable {
        public let id: UUID
        /// Höhe ÷ Breite des Bildes.
        public let aspect: Double

        public init(id: UUID, aspect: Double) {
            self.id = id
            self.aspect = aspect
        }
    }

    public private(set) var items: [Item]
    /// Merkt sich Gelöschtes, damit es beim Abgleich nicht von einem anderen Gerät zurückkommt.
    public private(set) var removed: Set<UUID>

    public init(items: [Item] = [], removed: Set<UUID> = []) {
        self.items = items
        self.removed = removed
    }

    public mutating func add(_ item: Item) {
        guard !items.contains(where: { $0.id == item.id }) else { return }
        items.append(item)
        removed.remove(item.id)
    }

    public mutating func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        removed.insert(id)
    }

    public static func merged(_ a: StickerLibrary, _ b: StickerLibrary) -> StickerLibrary {
        let removed = a.removed.union(b.removed)
        let known = Set(a.items.map(\.id))
        let items = (a.items + b.items.filter { !known.contains($0.id) }).filter { !removed.contains($0.id) }
        return StickerLibrary(items: items, removed: removed)
    }
}

public struct ImageBackupReport: Equatable, Sendable {
    public var uploaded = 0
    public var failures: [UUID: String] = [:]

    public init() {}
}

/// Bilder und eigene Sticker: Sie liegen auf dem Gerät und in der Cloud.
///
/// Ein Bild ändert sich nie. Deshalb reicht es, jedes einmal hochzuladen – auch
/// wenn es auf vielen Seiten vorkommt. Die Seiten speichern nur seine ID.
public actor ImageAssetStore {
    public enum StoreError: Error, Equatable {
        case unsupportedFormat
    }

    private let blobs: any BlobStore
    private let ownerID: UUID
    private let directory: URL
    private let manifestURL: URL
    private let libraryURL: URL
    private var uploaded: Set<UUID>
    private var library: StickerLibrary
    private var libraryNeedsSync = true
    /// Bilder aus dem gemeinsamen Katalog liegen im Ordner ihres Besitzers.
    private var sharedOwners: [UUID: UUID] = [:]

    private static let extensions = ["png", "jpg"]

    /// - Parameter directory: eigener Ordner für die Bilder und ihre Listen.
    public init(blobs: any BlobStore, ownerID: UUID, directory: URL) {
        self.blobs = blobs
        self.ownerID = ownerID
        self.directory = directory
        manifestURL = directory.appendingPathComponent("uploaded.json")
        libraryURL = directory.appendingPathComponent("stickers.json")
        if let data = try? Data(contentsOf: manifestURL),
           let stored = try? JSONDecoder().decode(Set<UUID>.self, from: data) {
            uploaded = stored
        } else {
            uploaded = []
        }
        if let data = try? Data(contentsOf: libraryURL),
           let stored = try? JSONDecoder().decode(StickerLibrary.self, from: data) {
            library = stored
        } else {
            library = StickerLibrary()
        }
    }

    public var stickers: [StickerLibrary.Item] { library.items }

    /// Datei eines Bildes auf dem Gerät, falls vorhanden.
    public nonisolated func localURL(for id: UUID) -> URL? {
        for ext in Self.extensions {
            let url = fileURL(id: id, ext: ext)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    private nonisolated func fileURL(id: UUID, ext: String) -> URL {
        directory.appendingPathComponent(id.lowercasedString + "." + ext)
    }

    /// PNG oder JPEG, erkannt an den ersten Bytes. Andere Formate lehnt Storage ab.
    static func fileExtension(of data: Data) -> String? {
        let start = [UInt8](data.prefix(3))
        if start == [0x89, 0x50, 0x4E] { return "png" }
        if start == [0xFF, 0xD8, 0xFF] { return "jpg" }
        return nil
    }

    /// Neues Bild auf dem Gerät ablegen. Der nächste Abgleich lädt es hoch.
    public func add(_ data: Data) throws -> UUID {
        guard let ext = Self.fileExtension(of: data) else { throw StoreError.unsupportedFormat }
        let id = UUID()
        try write(data, to: fileURL(id: id, ext: ext))
        return id
    }

    /// Bild-ID → Besitzer der veröffentlichten Sammelstücke.
    public func setSharedOwners(_ owners: [UUID: UUID]) {
        sharedOwners = owners
    }

    /// Fehlt das Bild auf dem Gerät, wird es aus der Cloud geholt.
    /// Ergebnis: Es ist jetzt da.
    public func fetch(_ id: UUID) async throws -> Bool {
        if localURL(for: id) != nil { return true }
        for ext in Self.extensions {
            let path = StoragePath.image(ownerID: sharedOwners[id] ?? ownerID, imageID: id, fileExtension: ext)
            guard let data = try await blobs.data(at: path) else { continue }
            guard Self.fileExtension(of: data) == ext else { throw StoreError.unsupportedFormat }
            try write(data, to: fileURL(id: id, ext: ext))
            remember(id)
            return true
        }
        return false
    }

    /// Alle Bilder hochladen, die noch nicht in der Cloud sind.
    public func uploadPending() async -> ImageBackupReport {
        var report = ImageBackupReport()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names {
            let url = directory.appendingPathComponent(name)
            let ext = url.pathExtension
            guard Self.extensions.contains(ext),
                  let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  !uploaded.contains(id)
            else { continue }
            do {
                let path = StoragePath.image(ownerID: ownerID, imageID: id, fileExtension: ext)
                try await blobs.put(Data(contentsOf: url), at: path)
                remember(id)
                report.uploaded += 1
            } catch {
                report.failures[id] = String(describing: error)
            }
        }
        return report
    }

    public func addSticker(_ item: StickerLibrary.Item) throws {
        library.add(item)
        try saveLibrary()
    }

    public func removeSticker(_ id: UUID) throws {
        library.remove(id)
        try saveLibrary()
    }

    /// Sticker-Liste mit der Cloud abgleichen: einmal pro Start und nach Änderungen.
    public func syncLibrary() async throws {
        guard libraryNeedsSync else { return }
        let path = StoragePath.stickerLibrary(ownerID: ownerID)
        var remote = StickerLibrary()
        if let data = try await blobs.data(at: path) {
            remote = try JSONDecoder().decode(StickerLibrary.self, from: data)
        }
        let merged = StickerLibrary.merged(library, remote)
        if merged != library {
            library = merged
            try saveLibrary()
        }
        if merged != remote {
            try await blobs.put(JSONEncoder().encode(merged), at: path)
        }
        libraryNeedsSync = false
    }

    private func saveLibrary() throws {
        libraryNeedsSync = true
        try write(JSONEncoder().encode(library), to: libraryURL)
    }

    private func remember(_ id: UUID) {
        uploaded.insert(id)
        if let data = try? JSONEncoder().encode(uploaded) {
            try? write(data, to: manifestURL)
        }
    }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
