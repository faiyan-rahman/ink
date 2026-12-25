import Foundation

/// Was mit der Handschrift einer Seite passieren soll.
public enum PageBackupAction: Equatable, Sendable {
    case nothing
    /// Datei hat sich geändert (oder war noch nie in der Cloud).
    case upload
    /// Datei fehlt auf dem Gerät, aber in der Cloud gibt es sie.
    case restore
    /// Beide Seiten haben Striche, und dieses Gerät kennt den Cloud-Stand nicht.
    case merge

    /// Die Grundregel: Was dieses Gerät nie gesehen hat, wird nie überschrieben.
    ///
    /// - Parameters:
    ///   - localStamp: Stempel der Datei auf dem Gerät, `nil` = keine Datei.
    ///   - syncedStamp: Stempel beim letzten Abgleich, `nil` = noch nie abgeglichen.
    ///   - hasRemote: Die Seite ist laut `drawing_path` schon in der Cloud.
    public static func decide(localStamp: String?, syncedStamp: String?, hasRemote: Bool) -> PageBackupAction {
        guard let localStamp else { return hasRemote ? .restore : .nothing }
        guard let syncedStamp else { return hasRemote ? .merge : .upload }
        return localStamp == syncedStamp ? .nothing : .upload
    }
}

/// Eine Seite, die geprüft werden soll.
public struct PageBackupItem: Sendable {
    public let pageID: UUID
    public let fileURL: URL
    public let remotePath: StoragePath
    public let hasRemote: Bool

    public init(page: Page, fileURL: URL) {
        pageID = page.id
        self.fileURL = fileURL
        remotePath = page.defaultDrawingPath
        hasRemote = page.drawingPath != nil
    }
}

public struct PageBackupReport: Equatable, Sendable {
    /// Jetzt in der Cloud: Die Seite braucht `drawing_path`, falls noch nicht gesetzt.
    public var uploaded: Set<UUID> = []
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
/// Grenze: Schreiben zwei Geräte abwechselnd auf derselben Seite, gewinnt der
/// letzte Upload. Das Zusammenführen kommt mit der Live-Übertragung (Phase C).
public actor PageBackup {
    private let blobs: any BlobStore
    private let manifestURL: URL
    /// Seiten-ID → Stempel beim letzten Abgleich.
    private var manifest: [UUID: String]

    public init(blobs: any BlobStore, manifestURL: URL) {
        self.blobs = blobs
        self.manifestURL = manifestURL
        // Fehlt oder ist die Liste kaputt, gilt jede Seite als noch nicht
        // abgeglichen: Das kostet einen Upload oder wird zusammengeführt,
        // verliert aber nichts.
        if let data = try? Data(contentsOf: manifestURL),
           let stored = try? JSONDecoder().decode([UUID: String].self, from: data) {
            manifest = stored
        } else {
            manifest = [:]
        }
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
        let localByID = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let remoteIDs = Set(remote.map(\.id))
        return remote.map { localByID[$0.id] ?? $0 } + local.filter { !remoteIDs.contains($0.id) }
    }

    private func process(_ item: PageBackupItem, report: inout PageBackupReport) async throws {
        let action = PageBackupAction.decide(
            localStamp: Self.stamp(of: item.fileURL),
            syncedStamp: manifest[item.pageID],
            hasRemote: item.hasRemote)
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
        _ = try InkCodec.decode(data) // Eine kaputte Datei darf kein Backup ersetzen.
        try await blobs.put(data, at: item.remotePath)
        remember(stamp, for: item.pageID)
        report.uploaded.insert(item.pageID)
    }

    private func restore(_ item: PageBackupItem, report: inout PageBackupReport) async throws {
        // Nicht gefunden: nichts zu retten. Beim nächsten Lauf wird erneut gefragt.
        guard let data = try await blobs.data(at: item.remotePath) else { return }
        _ = try InkCodec.decode(data)
        try Self.write(data, to: item.fileURL)
        remember(Self.stamp(of: item.fileURL), for: item.pageID)
        report.changedOnDevice.insert(item.pageID)
    }

    private func merge(_ item: PageBackupItem, report: inout PageBackupReport) async throws {
        let local = try InkCodec.decode(Data(contentsOf: item.fileURL))
        guard let remoteData = try await blobs.data(at: item.remotePath) else {
            try await upload(item, report: &report) // In der Cloud liegt doch nichts.
            return
        }
        let combined = InkCodec.encode(Self.merged(remote: try InkCodec.decode(remoteData), local: local))
        try Self.write(combined, to: item.fileURL)
        report.changedOnDevice.insert(item.pageID)
        try await upload(item, report: &report)
    }

    private func remember(_ stamp: String?, for pageID: UUID) {
        manifest[pageID] = stamp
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
