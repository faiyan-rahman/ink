import Foundation

// MARK: - Profile

public struct Profile: SyncableRecord {
    public static let tableName = "profiles"

    public let id: UUID
    public let ownerID: UUID
    public var displayName: String?
    public var avatarPath: String?
    /// Freie Einstellungen (z. B. Standard-Papier, Lieblingsstift).
    public var settings: [String: JSONValue]
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(userID: UUID, displayName: String? = nil, now: Date = Date()) {
        self.id = userID
        self.ownerID = userID
        self.displayName = displayName
        self.avatarPath = nil
        self.settings = [:]
        self.createdAt = now
        self.updatedAt = now
        self.clientUpdatedAt = now
        self.version = 0
        self.deletedAt = nil
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case displayName = "display_name"
        case avatarPath = "avatar_path"
        case settings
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
        try c.encode(displayName, forKey: .displayName)
        try c.encode(avatarPath, forKey: .avatarPath)
        try c.encode(settings, forKey: .settings)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

// MARK: - FontAsset

/// Eigene Schriftart. Heißt bewusst nicht `Font`, sonst kollidiert der Name
/// mit `SwiftUI.Font` in jeder View-Datei.
public struct FontAsset: SyncableRecord {
    public static let tableName = "fonts"

    public enum Format: String, Codable, Sendable, CaseIterable {
        case ttf, otf
    }

    public let id: UUID
    public let ownerID: UUID
    public var familyName: String
    public var displayName: String
    public var postScriptName: String
    public var storagePath: String
    public var format: Format
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(),
        ownerID: UUID,
        familyName: String,
        displayName: String,
        postScriptName: String,
        format: Format,
        now: Date = Date()
    ) {
        self.id = id
        self.ownerID = ownerID
        self.familyName = familyName
        self.displayName = displayName
        self.postScriptName = postScriptName
        self.format = format
        self.storagePath = StoragePath.font(ownerID: ownerID, fontID: id, format: format).path
        self.createdAt = now
        self.updatedAt = now
        self.clientUpdatedAt = now
        self.version = 0
        self.deletedAt = nil
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case familyName = "family_name"
        case displayName = "display_name"
        case postScriptName = "postscript_name"
        case storagePath = "storage_path"
        case format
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
        try c.encode(familyName, forKey: .familyName)
        try c.encode(displayName, forKey: .displayName)
        try c.encode(postScriptName, forKey: .postScriptName)
        try c.encode(storagePath, forKey: .storagePath)
        try c.encode(format, forKey: .format)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

// MARK: - Note

/// Textnotiz für den schlichten Block-Editor. `blocks` landet als JSONB-Array
/// in der Spalte `notes.blocks`.
public struct Note: SyncableRecord {
    public static let tableName = "notes"

    public let id: UUID
    public let ownerID: UUID
    public var folderID: UUID?
    public var title: String
    public var blocks: [Block]
    public var isPinned: Bool
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(),
        ownerID: UUID,
        folderID: UUID? = nil,
        title: String = "",
        blocks: [Block] = [Block(.paragraph)],
        isPinned: Bool = false,
        now: Date = Date()
    ) {
        self.id = id
        self.ownerID = ownerID
        self.folderID = folderID
        self.title = title
        self.blocks = blocks
        self.isPinned = isPinned
        self.createdAt = now
        self.updatedAt = now
        self.clientUpdatedAt = now
        self.version = 0
        self.deletedAt = nil
    }

    /// Ganze Notiz als Markdown (Export, Teilen, Suche).
    public var markdown: String { MarkdownCodec.markdown(from: blocks) }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case folderID = "folder_id"
        case title, blocks
        case isPinned = "is_pinned"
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
        try c.encode(blocks, forKey: .blocks)
        try c.encode(isPinned, forKey: .isPinned)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

// MARK: - CalendarEvent

public struct CalendarEvent: SyncableRecord {
    public static let tableName = "calendar_events"

    public let id: UUID
    public let ownerID: UUID
    public var title: String
    public var notes: String?
    public var startsAt: Date
    public var endsAt: Date
    public var isAllDay: Bool
    /// IANA-Zeitzone, z. B. "Europe/Berlin". Wichtig für ganztägige und
    /// wiederkehrende Termine (Sommerzeit!).
    public var timeZone: String
    /// RFC-5545-RRULE ohne "RRULE:"-Präfix, z. B. "FREQ=WEEKLY;BYDAY=MO".
    public var recurrenceRule: String?
    public var color: String?
    public var notebookID: UUID?
    public var noteID: UUID?
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(),
        ownerID: UUID,
        title: String,
        startsAt: Date,
        endsAt: Date,
        isAllDay: Bool = false,
        timeZone: String = TimeZone.current.identifier,
        recurrenceRule: String? = nil,
        notes: String? = nil,
        color: String? = nil,
        notebookID: UUID? = nil,
        noteID: UUID? = nil,
        now: Date = Date()
    ) {
        self.id = id
        self.ownerID = ownerID
        self.title = title
        self.notes = notes
        self.startsAt = startsAt
        self.endsAt = max(endsAt, startsAt) // DB-Constraint: ends_at >= starts_at
        self.isAllDay = isAllDay
        self.timeZone = timeZone
        self.recurrenceRule = recurrenceRule
        self.color = color
        self.notebookID = notebookID
        self.noteID = noteID
        self.createdAt = now
        self.updatedAt = now
        self.clientUpdatedAt = now
        self.version = 0
        self.deletedAt = nil
    }

    public var interval: DateInterval { DateInterval(start: startsAt, end: endsAt) }

    /// Überschneidet sich der (nicht wiederholte) Termin mit `range`?
    public func overlaps(_ range: DateInterval) -> Bool {
        startsAt < range.end && endsAt > range.start
            || startsAt == endsAt && range.contains(startsAt)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case title, notes
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case isAllDay = "is_all_day"
        case timeZone = "time_zone"
        case recurrenceRule = "recurrence_rule"
        case color
        case notebookID = "notebook_id"
        case noteID = "note_id"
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
        try c.encode(title, forKey: .title)
        try c.encode(notes, forKey: .notes)
        try c.encode(startsAt, forKey: .startsAt)
        try c.encode(endsAt, forKey: .endsAt)
        try c.encode(isAllDay, forKey: .isAllDay)
        try c.encode(timeZone, forKey: .timeZone)
        try c.encode(recurrenceRule, forKey: .recurrenceRule)
        try c.encode(color, forKey: .color)
        try c.encode(notebookID, forKey: .notebookID)
        try c.encode(noteID, forKey: .noteID)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}
