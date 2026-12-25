import Foundation

/// Die Dateien importierter PDFs: auf dem Gerät und in der Cloud.
/// Eine PDF-Datei ändert sich nie, die Notizen liegen getrennt in den Seiten.
public actor PDFFileStore {
    public enum StoreError: Error, Equatable {
        case notAPDF
    }

    private let blobs: any BlobStore
    private let ownerID: UUID
    private let directory: URL
    private let manifestURL: URL
    private var uploaded: Set<UUID>

    public init(blobs: any BlobStore, ownerID: UUID, directory: URL) {
        self.blobs = blobs
        self.ownerID = ownerID
        self.directory = directory
        manifestURL = directory.appendingPathComponent("uploaded.json")
        if let data = try? Data(contentsOf: manifestURL),
           let stored = try? JSONDecoder().decode(Set<UUID>.self, from: data) {
            uploaded = stored
        } else {
            uploaded = []
        }
    }

    private nonisolated func fileURL(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.lowercasedString + ".pdf")
    }

    /// Datei auf dem Gerät, falls vorhanden.
    public nonisolated func localURL(for id: UUID) -> URL? {
        let url = fileURL(id)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Eine PDF beginnt mit "%PDF", manche Programme schreiben ein paar Bytes davor.
    static func looksLikePDF(_ data: Data) -> Bool {
        data.prefix(1024).range(of: Data("%PDF".utf8)) != nil
    }

    /// Kopie ablegen. Der nächste Abgleich lädt sie hoch.
    public func add(fileAt source: URL, id: UUID) throws {
        let data = try Data(contentsOf: source, options: .mappedIfSafe)
        guard Self.looksLikePDF(data) else { throw StoreError.notAPDF }
        try write(data, to: fileURL(id))
    }

    /// Fehlt die Datei auf dem Gerät, kommt sie aus der Cloud. Ergebnis: Sie ist jetzt da.
    public func fetch(_ id: UUID) async throws -> Bool {
        if localURL(for: id) != nil { return true }
        guard let data = try await blobs.data(at: .pdf(ownerID: ownerID, documentID: id)) else { return false }
        guard Self.looksLikePDF(data) else { throw StoreError.notAPDF }
        try write(data, to: fileURL(id))
        remember(id)
        return true
    }

    public func uploadPending() async -> ImageBackupReport {
        var report = ImageBackupReport()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where name.hasSuffix(".pdf") {
            let url = directory.appendingPathComponent(name)
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  !uploaded.contains(id)
            else { continue }
            do {
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                try await blobs.put(data, at: .pdf(ownerID: ownerID, documentID: id))
                remember(id)
                report.uploaded += 1
            } catch {
                report.failures[id] = String(describing: error)
            }
        }
        return report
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

/// Was beim Import einer PDF entsteht: das Dokument, ein Notizbuch und eine
/// Seite je PDF-Seite. Ein PDF-Notizbuch hat kein Deckblatt.
public struct PDFImportPlan: Sendable {
    public enum PlanError: Error, Equatable {
        case noPages
        case tooLarge
    }

    /// Mehr nimmt der Speicher-Bucket nicht an (siehe Migration).
    public static let maxBytes: Int64 = 200 * 1024 * 1024

    public let record: PDFDocumentRecord
    public let notebook: Notebook
    public let pages: [Page]

    public struct PageSize: Equatable, Sendable {
        public let width: Double
        public let height: Double

        public init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }
    }

    public init(
        ownerID: UUID,
        fileName: String,
        byteSize: Int64,
        pageSizes: [PageSize],
        folderID: UUID?,
        sortIndex: Double,
        now: Date = Date()
    ) throws {
        guard !pageSizes.isEmpty else { throw PlanError.noPages }
        guard byteSize <= Self.maxBytes else { throw PlanError.tooLarge }
        let name = Self.cleanedFileName(fileName)
        let record = PDFDocumentRecord(
            ownerID: ownerID, fileName: name, pageCount: pageSizes.count, byteSize: byteSize, now: now)
        let notebook = Notebook(
            ownerID: ownerID, folderID: folderID, title: Self.title(from: name),
            paperTemplate: PaperSpec.default.encoded, sortIndex: sortIndex, now: now)
        self.record = record
        self.notebook = notebook
        pages = pageSizes.enumerated().map { index, size in
            Page(
                ownerID: ownerID,
                notebookID: notebook.id,
                sortIndex: Double(index + 1) * SortIndex.step,
                width: max(1, size.width),
                height: max(1, size.height),
                pdf: (documentID: record.id, pageIndex: index),
                now: now)
        }
    }

    static func cleanedFileName(_ fileName: String) -> String {
        let trimmed = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Dokument.pdf" : String(trimmed.prefix(300))
    }

    /// Titel des Notizbuchs: der Dateiname ohne Endung.
    static func title(from fileName: String) -> String {
        let title = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
        return title.isEmpty ? fileName : String(title.prefix(200))
    }
}
