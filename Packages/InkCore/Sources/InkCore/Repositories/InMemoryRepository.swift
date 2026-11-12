import Foundation

/// Einfache Implementierung im Arbeitsspeicher.
///
/// `actor` statt `class`: Mehrere Tasks dürfen gleichzeitig lesen/schreiben,
/// der Actor sorgt dafür, dass das nacheinander passiert (keine Data Races –
/// Swift 6 prüft das beim Kompilieren).
public actor InMemoryRepository<Record: SyncableRecord>: RecordRepository {
    private var storage: [UUID: Record] = [:]
    private var observers: [UUID: AsyncStream<[Record]>.Continuation] = [:]
    private let sort: @Sendable (Record, Record) -> Bool

    public init(
        _ initial: [Record] = [],
        sortedBy sort: @escaping @Sendable (Record, Record) -> Bool = { $0.createdAt < $1.createdAt }
    ) {
        self.sort = sort
        for record in initial { storage[record.id] = record }
    }

    public func record(id: UUID) -> Record? {
        storage[id]
    }

    public func all() -> [Record] {
        storage.values.filter { !$0.isDeleted }.sorted(by: sort)
    }

    /// Inklusive gelöschter Einträge (für Papierkorb und Tests).
    public func allIncludingDeleted() -> [Record] {
        storage.values.sorted(by: sort)
    }

    public func save(_ record: Record) {
        storage[record.id] = record
        notify()
    }

    public func delete(id: UUID) {
        guard var record = storage[id] else { return }
        record.softDelete()
        storage[id] = record
        notify()
    }

    public nonisolated func observeAll() -> AsyncStream<[Record]> {
        let (stream, continuation) = AsyncStream<[Record]>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let token = UUID()
        Task { await self.addObserver(continuation, token: token) }
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            Task { await self.removeObserver(token) }
        }
        return stream
    }

    private func addObserver(_ continuation: AsyncStream<[Record]>.Continuation, token: UUID) {
        observers[token] = continuation
        continuation.yield(all())
    }

    private func removeObserver(_ token: UUID) {
        observers[token] = nil
    }

    private func notify() {
        let snapshot = all()
        for continuation in observers.values { continuation.yield(snapshot) }
    }

    /// Hilfsfunktion für die Spezial-Abfragen unten.
    func filtered(_ isIncluded: (Record) -> Bool) -> [Record] {
        all().filter(isIncluded)
    }
}

// Die speziellen Protokolle per Extension – je eine Zeile Logik.

extension InMemoryRepository: FolderRepository where Record == Folder {
    public func children(of parentID: UUID?) -> [Folder] {
        filtered { $0.parentID == parentID }.sorted { $0.sortIndex < $1.sortIndex }
    }
}

extension InMemoryRepository: NotebookRepository where Record == Notebook {
    public func notebooks(inFolder folderID: UUID?) -> [Notebook] {
        filtered { $0.folderID == folderID }.sorted { $0.sortIndex < $1.sortIndex }
    }
}

extension InMemoryRepository: PageRepository where Record == Page {
    public func pages(inNotebook notebookID: UUID) -> [Page] {
        filtered { $0.notebookID == notebookID }.sorted { $0.sortIndex < $1.sortIndex }
    }
}

extension InMemoryRepository: NoteRepository where Record == Note {
    public func notes(inFolder folderID: UUID?) -> [Note] {
        filtered { $0.folderID == folderID }.sorted { $0.clientUpdatedAt > $1.clientUpdatedAt }
    }
}

extension InMemoryRepository: FontRepository where Record == FontAsset {}

extension InMemoryRepository: PDFDocumentRepository where Record == PDFDocumentRecord {}

extension InMemoryRepository: CalendarEventRepository where Record == CalendarEvent {
    public func events(in range: DateInterval) -> [CalendarEvent] {
        filtered { $0.overlaps(range) }.sorted { $0.startsAt < $1.startsAt }
    }
}

public actor InMemoryBlobStore: BlobStore {
    private var blobs: [StoragePath: Data] = [:]

    public init() {}

    public func data(at path: StoragePath) -> Data? { blobs[path] }
    public func put(_ data: Data, at path: StoragePath) { blobs[path] = data }
    public func remove(at path: StoragePath) { blobs[path] = nil }
}
