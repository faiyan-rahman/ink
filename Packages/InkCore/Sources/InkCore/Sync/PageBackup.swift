import Foundation

/// Was mit der Handschrift einer Seite passieren soll.
public enum PageBackupAction: Equatable, Sendable {
    case nothing
    /// Datei hat sich geändert (oder war noch nie in der Cloud).
    case upload
    /// Datei fehlt auf dem Gerät oder ist unverändert, und in der Cloud gibt es Neueres.
    case restore
    /// Beide Seiten haben Änderungen, die die andere nicht kennt.
    case merge

    /// Die Grundregel: Was dieses Gerät nie gesehen hat, wird nie überschrieben.
    ///
    /// - Parameters:
    ///   - localStamp: Stempel der Datei auf dem Gerät, `nil` = keine Datei.
    ///   - syncedStamp: Stempel beim letzten Abgleich, `nil` = noch nie abgeglichen.
    ///   - hasRemote: Die Seite ist laut `drawing_path` schon in der Cloud.
    ///   - remoteRevision: Revision laut Server. `nil` = Seite von vor dem Live-Update.
    ///   - syncedRevision: Revision beim letzten Abgleich dieses Geräts.
    public static func decide(
        localStamp: String?,
        syncedStamp: String?,
        hasRemote: Bool,
        remoteRevision: String? = nil,
        syncedRevision: String? = nil
    ) -> PageBackupAction {
        guard let localStamp else { return hasRemote ? .restore : .nothing }
        guard let syncedStamp else { return hasRemote ? .merge : .upload }
        let localChanged = localStamp != syncedStamp
        let remoteChanged = remoteRevision != nil && remoteRevision != syncedRevision
        switch (localChanged, remoteChanged) {
        case (false, false): return .nothing
        case (true, false): return .upload
        case (false, true): return .restore // ersetzen, damit auch Radiertes verschwindet
        case (true, true): return .merge
        }
    }
}

/// Eine Seite, die geprüft werden soll.
public struct PageBackupItem: Sendable {
    public let pageID: UUID
    public let fileURL: URL
    public let remotePath: StoragePath
    public let hasRemote: Bool
    public let remoteRevision: String?

    public init(page: Page, fileURL: URL) {
        pageID = page.id
        self.fileURL = fileURL
        remotePath = page.defaultDrawingPath
        hasRemote = page.drawingPath != nil
        remoteRevision = page.drawingRevision
    }
}

public struct PageBackupReport: Equatable, Sendable {
    /// Jetzt in der Cloud: Die Seite braucht `drawing_path`, falls noch nicht gesetzt.
    public var uploaded: Set<UUID> = []
    /// Die neue Revision jeder hochgeladenen Seite: gehört in die `pages`-Zeile.
    public var revisions: [UUID: String] = [:]
    /// Datei auf dem Gerät wurde ersetzt: Ein offener Editor muss neu laden.
    public var changedOnDevice: Set<UUID> = []
    /// Hat nicht geklappt und wird beim nächsten Lauf erneut versucht.
    public var failures: [UUID: String] = [:]
    /// So viele der geprüften Seiten sind in der Cloud auf dem neuesten Stand.
    public var safeCount = 0

    public init() {}
}

/// Sichert die Handschrift jeder Seite in Supabase Storage und holt sie
/// zurück, wenn sie auf dem Gerät fehlt (z. B. nach einer Neuinstallation).
///
/// In der Cloud liegt dieselbe Datei wie auf dem Gerät (`InkCodec`). Ob sich
/// eine Datei geändert hat, verrät ihr Stempel (Größe + Änderungszeit). So muss
/// nicht bei jedem Lauf jede Seite gelesen werden.
///
/// Mehrere Geräte: Jeder Upload bekommt eine neue Revision. Hat nur die Cloud sich
/// geändert, wird die Datei ersetzt. Haben beide sich geändert, werden die Stände
/// zusammengeführt; dabei kann auf der anderen Seite Radiertes zurückkommen.
public actor PageBackup {
    private let blobs: any BlobStore
    private let manifestURL: URL
    private struct Entry: Codable, Equatable {
        var stamp: String
        var revision: String?
    }

    /// Seiten-ID → Stand beim letzten Abgleich.
    private var manifest: [UUID: Entry]

    public init(blobs: any BlobStore, manifestURL: URL) {
        self.blobs = blobs
        self.manifestURL = manifestURL
        // Fehlt oder ist die Liste kaputt, gilt jede Seite als noch nicht
        // abgeglichen: Das kostet einen Upload oder wird zusammengeführt,
        // verliert aber nichts.
        let data = try? Data(contentsOf: manifestURL)
        if let data, let stored = try? JSONDecoder().decode([UUID: Entry].self, from: data) {
            manifest = stored
        } else if let data, let old = try? JSONDecoder().decode([UUID: String].self, from: data) {
            // Liste aus der Zeit vor der Live-Übertragung: nur Stempel.
            manifest = old.mapValues { Entry(stamp: $0, revision: nil) }
        } else {
            manifest = [:]
        }
    }

    /// Stempel beim letzten Abgleich (für Tests).
    func syncedStamp(for pageID: UUID) -> String? {
        manifest[pageID]?.stamp
    }

    public func run(_ items: [PageBackupItem]) async -> PageBackupReport {
        var report = PageBackupReport()
        for item in items {
            do {
                try await process(item, report: &report)
                if manifest[item.pageID] != nil { report.safeCount += 1 }
            } catch {
                report.failures[item.pageID] = String(describing: error)
            }
        }
        return report
    }

    /// Alle Striche beider Stände; dieselbe ID zählt nur einmal, die lokale gewinnt.
    public static func merged(remote: [Stroke], local: [Stroke]) -> [Stroke] {
        PageContent.union(remote: remote, local: local)
    }

    private func process(_ item: PageBackupItem, report: inout PageBackupReport) async throws {
        let action = PageBackupAction.decide(
            localStamp: Self.stamp(of: item.fileURL),
            syncedStamp: manifest[item.pageID]?.stamp,
            hasRemote: item.hasRemote,
            remoteRevision: item.remoteRevision,
            syncedRevision: manifest[item.pageID]?.revision)
        switch action {
        case .nothing:
            break
        case .upload:
            try await upload(item, report: &report)
        case .restore:
            try await restore(item, report: &report)
        case .merge:
            try await merge(item, report: &report)
        }
    }

    private func upload(_ item: PageBackupItem, report: inout PageBackupReport) async throws {
        // Stempel VOR dem Lesen: Ändert sich die Datei währenddessen, fällt das
        // beim nächsten Lauf auf.
        let stamp = Self.stamp(of: item.fileURL)
        let data = try Data(contentsOf: item.fileURL)
        _ = try InkCodec.decodeContent(data) // Eine kaputte Datei darf kein Backup ersetzen.
        try await blobs.put(data, at: item.remotePath)
        let revision = UUID().uuidString
        remember(stamp, revision: revision, for: item.pageID)
        report.uploaded.insert(item.pageID)
        report.revisions[item.pageID] = revision
    }

    private func restore(_ item: PageBackupItem, report: inout PageBackupReport) async throws {
        // Nicht gefunden: nichts zu retten. Beim nächsten Lauf wird erneut gefragt.
        guard let data = try await blobs.data(at: item.remotePath) else { return }
        _ = try InkCodec.decodeContent(data)
        try Self.write(data, to: item.fileURL)
        remember(Self.stamp(of: item.fileURL), revision: item.remoteRevision, for: item.pageID)
        report.changedOnDevice.insert(item.pageID)
    }

    private func merge(_ item: PageBackupItem, report: inout PageBackupReport) async throws {
        let local = try InkCodec.decodeContent(Data(contentsOf: item.fileURL))
        guard let remoteData = try await blobs.data(at: item.remotePath) else {
            try await upload(item, report: &report) // In der Cloud liegt doch nichts.
            return
        }
        let combined = try InkCodec.encode(
            PageContent.merged(remote: try InkCodec.decodeContent(remoteData), local: local))
        try Self.write(combined, to: item.fileURL)
        report.changedOnDevice.insert(item.pageID)
        try await upload(item, report: &report)
    }

    private func remember(_ stamp: String?, revision: String?, for pageID: UUID) {
        manifest[pageID] = stamp.map { Entry(stamp: $0, revision: revision) }
        if let data = try? JSONEncoder().encode(manifest) {
            try? Self.write(data, to: manifestURL)
        }
    }

    private static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private static func stamp(of url: URL) -> String? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber,
              let modified = attributes[.modificationDate] as? Date
        else { return nil }
        return "\(size.int64Value)-\(modified.timeIntervalSince1970)"
    }
}
