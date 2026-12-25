import Foundation

// Warum eigenes `encode(to:)`?
// Das automatisch erzeugte Codable LÄSST nil-Werte WEG (encodeIfPresent).
// Bei einem Upsert heißt "Spalte fehlt" aber "nicht ändern" – ein Ordner, der
// zurück auf die oberste Ebene verschoben wird (parentID = nil), bliebe auf dem
// Server im alten Ordner. Darum schreiben wir nil explizit als JSON-null.
// Das Dekodieren bleibt automatisch (über die CodingKeys).

// MARK: - Folder

public struct Folder: SyncableRecord {
    public static let tableName = "folders"

    public let id: UUID
    public let ownerID: UUID
    public var parentID: UUID?
    public var name: String
    public var sortIndex: Double
    public var color: String?
    public var icon: String?
    /// Optional, weil früher gespeicherte Ordner das Feld noch nicht haben.
    /// Von außen immer über `isFavorite`.
    private var favorite: Bool?

    public var isFavorite: Bool {
        get { favorite ?? false }
        set { favorite = newValue }
    }
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(),
        ownerID: UUID,
        parentID: UUID? = nil,
        name: String,
        sortIndex: Double = 0,
        color: String? = nil,
        icon: String? = nil,
        now: Date = Date()
    ) {
        self.id = id
        self.ownerID = ownerID
        self.parentID = parentID
        self.name = name
        self.sortIndex = sortIndex
        self.color = color
        self.icon = icon
        self.favorite = false
        self.createdAt = now
        self.updatedAt = now
        self.clientUpdatedAt = now
        self.version = 0 // 0 = noch nie auf dem Server gewesen
        self.deletedAt = nil
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case parentID = "parent_id"
        case name
        case sortIndex = "sort_index"
        case color, icon, favorite
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case clientUpdatedAt = "client_updated_at"
        case version
        case deletedAt = "deleted_at"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(ownerID, forKey: .ownerID)
        try c.encode(parentID, forKey: .parentID)
        try c.encode(name, forKey: .name)
        try c.encode(sortIndex, forKey: .sortIndex)
        try c.encode(color, forKey: .color)
        try c.encode(icon, forKey: .icon)
        try c.encode(isFavorite, forKey: .favorite)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

// MARK: - Notebook

public struct Notebook: SyncableRecord {
    public static let tableName = "notebooks"

    public let id: UUID
    public let ownerID: UUID
    public var folderID: UUID?
    public var title: String
    public var coverStyle: String
    public var paperTemplate: String
    public var sortIndex: Double
    public var lastOpenedAt: Date?
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(),
        ownerID: UUID,
        folderID: UUID? = nil,
        title: String,
        coverStyle: String = "default",
        paperTemplate: String = "blank",
        sortIndex: Double = 0,
        now: Date = Date()
    ) {
        self.id = id
        self.ownerID = ownerID
        self.folderID = folderID
        self.title = title
        self.coverStyle = coverStyle
        self.paperTemplate = paperTemplate
        self.sortIndex = sortIndex
        self.lastOpenedAt = nil
        self.createdAt = now
        self.updatedAt = now
        self.clientUpdatedAt = now
        self.version = 0
        self.deletedAt = nil
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case folderID = "folder_id"
        case title
        case coverStyle = "cover_style"
        case paperTemplate = "paper_template"
        case sortIndex = "sort_index"
        case lastOpenedAt = "last_opened_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case clientUpdatedAt = "client_updated_at"
        case version
        case deletedAt = "deleted_at"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(ownerID, forKey: .ownerID)
        try c.encode(folderID, forKey: .folderID)
        try c.encode(title, forKey: .title)
        try c.encode(coverStyle, forKey: .coverStyle)
        try c.encode(paperTemplate, forKey: .paperTemplate)
        try c.encode(sortIndex, forKey: .sortIndex)
        try c.encode(lastOpenedAt, forKey: .lastOpenedAt)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

// MARK: - Page

/// Eine Seite. Die Striche (`InkCodec`) liegen auf dem Gerät und als Sicherung
/// in Storage unter `drawingPath`. `nil` = noch nie hochgeladen.
public struct Page: SyncableRecord {
    public static let tableName = "pages"

    /// A4 in Punkten (1/72 Zoll), wie PDF.
    public static let a4 = (width: 595.0, height: 842.0)

    public let id: UUID
    public let ownerID: UUID
    public var notebookID: UUID
    public var sortIndex: Double
    public var template: String
    public var width: Double
    public var height: Double
    public var drawingPath: String?
    /// Ändert sich bei jedem Upload der Handschrift. So erkennen andere Geräte
    /// eine neuere Fassung.
    public var drawingRevision: String?
    /// Kapitelname fürs Register. `nil` = kein Kapitel.
    public var sectionTitle: String?
    /// Optional, weil früher gespeicherte Seiten das Feld noch nicht haben.
    /// Von außen immer über `isBookmarked`.
    private var bookmarked: Bool?
    public var pdfDocumentID: UUID?
    public var pdfPageIndex: Int?
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public var isBookmarked: Bool {
        get { bookmarked ?? false }
        set { bookmarked = newValue }
    }

    public init(
        id: UUID = UUID(),
        ownerID: UUID,
        notebookID: UUID,
        sortIndex: Double = 0,
        template: String = "blank",
        width: Double = Page.a4.width,
        height: Double = Page.a4.height,
        pdf: (documentID: UUID, pageIndex: Int)? = nil,
        now: Date = Date()
    ) {
        self.id = id
        self.ownerID = ownerID
        self.notebookID = notebookID
        self.sortIndex = sortIndex
        self.template = template
        self.width = width
        self.height = height
        self.drawingPath = nil
        self.drawingRevision = nil
        self.sectionTitle = nil
        self.bookmarked = false
        self.pdfDocumentID = pdf?.documentID
        self.pdfPageIndex = pdf?.pageIndex
        self.createdAt = now
        self.updatedAt = now
        self.clientUpdatedAt = now
        self.version = 0
        self.deletedAt = nil
    }

    /// Wohin die Zeichnung dieser Seite in Storage gehört.
    public var defaultDrawingPath: StoragePath {
        .drawing(ownerID: ownerID, pageID: id)
    }

    /// Realtime-Kanal für Live-Striche dieser Seite.
    public var realtimeTopic: String { RealtimeTopic.page(id) }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case notebookID = "notebook_id"
        case sortIndex = "sort_index"
        case template, width, height
        case drawingPath = "drawing_path"
        case drawingRevision = "drawing_revision"
        case sectionTitle = "section_title"
        case bookmarked
        case pdfDocumentID = "pdf_document_id"
        case pdfPageIndex = "pdf_page_index"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case clientUpdatedAt = "client_updated_at"
        case version
        case deletedAt = "deleted_at"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(ownerID, forKey: .ownerID)
        try c.encode(notebookID, forKey: .notebookID)
        try c.encode(sortIndex, forKey: .sortIndex)
        try c.encode(template, forKey: .template)
        try c.encode(width, forKey: .width)
        try c.encode(height, forKey: .height)
        try c.encode(drawingPath, forKey: .drawingPath)
        try c.encode(drawingRevision, forKey: .drawingRevision)
        try c.encode(sectionTitle, forKey: .sectionTitle)
        try c.encode(isBookmarked, forKey: .bookmarked)
        try c.encode(pdfDocumentID, forKey: .pdfDocumentID)
        try c.encode(pdfPageIndex, forKey: .pdfPageIndex)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

// MARK: - PDFDocument

public struct PDFDocumentRecord: SyncableRecord {
    public static let tableName = "pdf_documents"

    public let id: UUID
    public let ownerID: UUID
    public var fileName: String
    public var storagePath: String
    public var pageCount: Int
    public var byteSize: Int64
    public var sha256: String?
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(),
        ownerID: UUID,
        fileName: String,
        pageCount: Int,
        byteSize: Int64,
        sha256: String? = nil,
        now: Date = Date()
    ) {
        self.id = id
        self.ownerID = ownerID
        self.fileName = fileName
        self.storagePath = StoragePath.pdf(ownerID: ownerID, documentID: id).path
        self.pageCount = pageCount
        self.byteSize = byteSize
        self.sha256 = sha256
        self.createdAt = now
        self.updatedAt = now
        self.clientUpdatedAt = now
        self.version = 0
        self.deletedAt = nil
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case fileName = "file_name"
        case storagePath = "storage_path"
        case pageCount = "page_count"
        case byteSize = "byte_size"
        case sha256
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case clientUpdatedAt = "client_updated_at"
        case version
        case deletedAt = "deleted_at"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(ownerID, forKey: .ownerID)
        try c.encode(fileName, forKey: .fileName)
        try c.encode(storagePath, forKey: .storagePath)
        try c.encode(pageCount, forKey: .pageCount)
        try c.encode(byteSize, forKey: .byteSize)
        try c.encode(sha256, forKey: .sha256)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}
