import Foundation

/// Repository-Protokolle: die einzige Art, wie Views und ViewModels an Daten
/// kommen.
///
/// Warum Protokolle?
/// - InkApp hängt nur von InkCore ab, nicht von Supabase/SwiftData. Die echte
///   Implementierung (lokaler Cache + Offline-Queue + Supabase) lebt in InkSync.
/// - Für Tests und zum UI-Bauen ohne Netz gibt es `InMemoryRepository`.
/// - Die UI (z. B. der Canvas) lässt sich bauen, bevor der Sync fertig ist.
///
/// Alle Methoden arbeiten **lokal zuerst**: `save` schreibt sofort in den
/// lokalen Speicher und reiht die Änderung für den Upload ein. Die UI wartet
/// nie aufs Netzwerk.
public protocol RecordRepository<Record>: Sendable {
    associatedtype Record: SyncableRecord

    func record(id: UUID) async throws -> Record?
    /// Alle nicht gelöschten Einträge.
    func all() async throws -> [Record]
    /// Neu anlegen oder überschreiben. Die Implementierung setzt nichts selbst –
    /// der Aufrufer hat vorher `touch()` aufgerufen.
    func save(_ record: Record) async throws
    /// Soft-Delete (Papierkorb).
    func delete(id: UUID) async throws
    /// Liefert sofort den aktuellen Stand und danach bei jeder Änderung
    /// (lokal oder vom Server) den neuen – ideal für SwiftUI-`.task {}`.
    func observeAll() -> AsyncStream<[Record]>
}

public protocol FolderRepository: RecordRepository where Record == Folder {
    func children(of parentID: UUID?) async throws -> [Folder]
}

public protocol NotebookRepository: RecordRepository where Record == Notebook {
    func notebooks(inFolder folderID: UUID?) async throws -> [Notebook]
}

public protocol PageRepository: RecordRepository where Record == Page {
    func pages(inNotebook notebookID: UUID) async throws -> [Page]
}

public protocol NoteRepository: RecordRepository where Record == Note {
    func notes(inFolder folderID: UUID?) async throws -> [Note]
}

public protocol FontRepository: RecordRepository where Record == FontAsset {}

public protocol PDFDocumentRepository: RecordRepository where Record == PDFDocumentRecord {}

public protocol CalendarEventRepository: RecordRepository where Record == CalendarEvent {
    func events(in range: DateInterval) async throws -> [CalendarEvent]
}

/// Binärdateien (Zeichnungen, PDFs, Schriften, Bilder). Getrennt von den
/// Zeilen, weil sie anders gecacht und hochgeladen werden.
public protocol BlobStore: Sendable {
    func data(at path: StoragePath) async throws -> Data?
    func put(_ data: Data, at path: StoragePath) async throws
    func remove(at path: StoragePath) async throws
}

/// Alles zusammen – wird einmal in der App erzeugt und per Environment
/// an die Views gereicht.
public struct Repositories: Sendable {
    public var folders: any FolderRepository
    public var notebooks: any NotebookRepository
    public var pages: any PageRepository
    public var notes: any NoteRepository
    public var fonts: any FontRepository
    public var pdfDocuments: any PDFDocumentRepository
    public var calendarEvents: any CalendarEventRepository
    public var blobs: any BlobStore

    public init(
        folders: any FolderRepository,
        notebooks: any NotebookRepository,
        pages: any PageRepository,
        notes: any NoteRepository,
        fonts: any FontRepository,
        pdfDocuments: any PDFDocumentRepository,
        calendarEvents: any CalendarEventRepository,
        blobs: any BlobStore
    ) {
        self.folders = folders
        self.notebooks = notebooks
        self.pages = pages
        self.notes = notes
        self.fonts = fonts
        self.pdfDocuments = pdfDocuments
        self.calendarEvents = calendarEvents
        self.blobs = blobs
    }

    /// Alles im Speicher – für Tests und UI-Entwicklung ohne Backend.
    public static func inMemory() -> Repositories {
        Repositories(
            folders: InMemoryRepository<Folder>(),
            notebooks: InMemoryRepository<Notebook>(),
            pages: InMemoryRepository<Page>(),
            notes: InMemoryRepository<Note>(),
            fonts: InMemoryRepository<FontAsset>(),
            pdfDocuments: InMemoryRepository<PDFDocumentRecord>(),
            calendarEvents: InMemoryRepository<CalendarEvent>(),
            blobs: InMemoryBlobStore()
        )
    }
}
