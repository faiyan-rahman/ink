import Foundation

/// Ein Kartenstapel.
public struct Deck: SyncableRecord {
    public static let tableName = "decks"

    public let id: UUID
    public let ownerID: UUID
    public var name: String
    public var sortIndex: Double
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(id: UUID = UUID(), ownerID: UUID, name: String, sortIndex: Double = 0, now: Date = Date()) {
        self.id = id
        self.ownerID = ownerID
        self.name = name
        self.sortIndex = sortIndex
        createdAt = now
        updatedAt = now
        clientUpdatedAt = now
        version = 0
        deletedAt = nil
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case name
        case sortIndex = "sort_index"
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
        try c.encode(name, forKey: .name)
        try c.encode(sortIndex, forKey: .sortIndex)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

/// Eine Lernkarte: Vorder- und Rückseite aus Text, Bild oder beidem.
public struct Card: SyncableRecord {
    public static let tableName = "cards"

    public let id: UUID
    public let ownerID: UUID
    public var deckID: UUID
    public var frontText: String
    public var backText: String
    public var frontImageID: UUID?
    public var backImageID: UUID?
    /// Leichtigkeit: je höher, desto schneller wachsen die Abstände.
    public var ease: Double
    public var intervalDays: Int
    public var repetitions: Int
    public var lapses: Int
    public var dueAt: Date
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(),
        ownerID: UUID,
        deckID: UUID,
        frontText: String = "",
        backText: String = "",
        frontImageID: UUID? = nil,
        backImageID: UUID? = nil,
        now: Date = Date()
    ) {
        self.id = id
        self.ownerID = ownerID
        self.deckID = deckID
        self.frontText = frontText
        self.backText = backText
        self.frontImageID = frontImageID
        self.backImageID = backImageID
        ease = CardScheduler.startEase
        intervalDays = 0
        repetitions = 0
        lapses = 0
        dueAt = now
        createdAt = now
        updatedAt = now
        clientUpdatedAt = now
        version = 0
        deletedAt = nil
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case deckID = "deck_id"
        case frontText = "front_text"
        case backText = "back_text"
        case frontImageID = "front_image_id"
        case backImageID = "back_image_id"
        case ease
        case intervalDays = "interval_days"
        case repetitions, lapses
        case dueAt = "due_at"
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
        try c.encode(deckID, forKey: .deckID)
        try c.encode(frontText, forKey: .frontText)
        try c.encode(backText, forKey: .backText)
        try c.encode(frontImageID, forKey: .frontImageID)
        try c.encode(backImageID, forKey: .backImageID)
        try c.encode(ease, forKey: .ease)
        try c.encode(intervalDays, forKey: .intervalDays)
        try c.encode(repetitions, forKey: .repetitions)
        try c.encode(lapses, forKey: .lapses)
        try c.encode(dueAt, forKey: .dueAt)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

/// Wann eine Karte wieder drankommt (angelehnt an das bewährte SM-2-Verfahren).
public enum CardScheduler {
    public enum Rating: String, CaseIterable, Sendable {
        case again, hard, good, easy
    }

    public static let startEase = 2.5
    public static let minimumEase = 1.3
    /// „Nochmal“: kurz darauf in derselben Sitzung.
    public static let againDelay: TimeInterval = 10 * 60
    private static let secondsPerDay: TimeInterval = 86_400

    public static func reviewed(_ card: Card, rating: Rating, now: Date = Date()) -> Card {
        var next = card
        switch rating {
        case .again:
            next.ease = max(minimumEase, card.ease - 0.2)
            next.repetitions = 0
            next.lapses += 1
            next.intervalDays = 0
            next.dueAt = now.addingTimeInterval(againDelay)
            return next
        case .hard:
            next.ease = max(minimumEase, card.ease - 0.15)
            next.intervalDays = card.repetitions == 0 ? 1 : max(1, Int((Double(card.intervalDays) * 1.2).rounded()))
        case .good:
            switch card.repetitions {
            case 0: next.intervalDays = 1
            case 1: next.intervalDays = 3
            default: next.intervalDays = max(card.intervalDays + 1, Int((Double(card.intervalDays) * card.ease).rounded()))
            }
        case .easy:
            next.ease = card.ease + 0.15
            next.intervalDays = card.repetitions == 0
                ? 4
                : max(card.intervalDays + 2, Int((Double(card.intervalDays) * card.ease * 1.3).rounded()))
        }
        next.repetitions += 1
        next.dueAt = now.addingTimeInterval(Double(next.intervalDays) * secondsPerDay)
        return next
    }

    /// Text auf dem Bewertungsknopf, z. B. „3 Tage“.
    public static func label(for rating: Rating, card: Card) -> String {
        if rating == .again { return "10 Min." }
        let days = reviewed(card, rating: rating).intervalDays
        return days == 1 ? "1 Tag" : "\(days) Tage"
    }
}

/// Eine Tagesaufgabe.
public struct StudyTask: SyncableRecord {
    public static let tableName = "study_tasks"

    public let id: UUID
    public let ownerID: UUID
    public var title: String
    /// Kalendertag (siehe `StudyDay`). `nil` = ohne Datum.
    public var dueDay: String?
    public var completedAt: Date?
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(id: UUID = UUID(), ownerID: UUID, title: String, dueDay: String? = nil, now: Date = Date()) {
        self.id = id
        self.ownerID = ownerID
        self.title = title
        self.dueDay = dueDay
        completedAt = nil
        createdAt = now
        updatedAt = now
        clientUpdatedAt = now
        version = 0
        deletedAt = nil
    }

    public var isCompleted: Bool { completedAt != nil }

    /// Gehört in die Heute-Liste: fällig, überfällig, ohne Datum oder heute erledigt.
    public func isForToday(today: String, calendar: Calendar = .current) -> Bool {
        if let completedAt { return StudyDay.string(from: completedAt, calendar: calendar) == today }
        guard let dueDay else { return true }
        return dueDay <= today // yyyy-MM-dd sortiert wie das Datum
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case title
        case dueDay = "due_day"
        case completedAt = "completed_at"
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
        try c.encode(dueDay, forKey: .dueDay)
        try c.encode(completedAt, forKey: .completedAt)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

/// Eine Gewohnheit.
public struct Habit: SyncableRecord {
    public static let tableName = "habits"

    public let id: UUID
    public let ownerID: UUID
    public var name: String
    public var sortIndex: Double
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(id: UUID = UUID(), ownerID: UUID, name: String, sortIndex: Double = 0, now: Date = Date()) {
        self.id = id
        self.ownerID = ownerID
        self.name = name
        self.sortIndex = sortIndex
        createdAt = now
        updatedAt = now
        clientUpdatedAt = now
        version = 0
        deletedAt = nil
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case name
        case sortIndex = "sort_index"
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
        try c.encode(name, forKey: .name)
        try c.encode(sortIndex, forKey: .sortIndex)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

/// Ein Haken an einem Tag. Abhaken rückgängig machen heißt: Zeile als gelöscht markieren.
public struct HabitCheck: SyncableRecord {
    public static let tableName = "habit_checks"

    public let id: UUID
    public let ownerID: UUID
    public var habitID: UUID
    public var day: String
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(ownerID: UUID, habitID: UUID, day: String, now: Date = Date()) {
        id = Self.id(habitID: habitID, day: day)
        self.ownerID = ownerID
        self.habitID = habitID
        self.day = day
        createdAt = now
        updatedAt = now
        clientUpdatedAt = now
        version = 0
        deletedAt = nil
    }

    /// Dieselbe ID auf jedem Gerät: So entstehen keine doppelten Haken,
    /// wenn zwei Geräte offline denselben Tag abhaken.
    public static func id(habitID: UUID, day: String) -> UUID {
        let number = UInt32(day.filter(\.isNumber)) ?? 0
        var bytes = habitID.uuid
        bytes.12 ^= UInt8(number >> 24)
        bytes.13 ^= UInt8((number >> 16) & 0xFF)
        bytes.14 ^= UInt8((number >> 8) & 0xFF)
        bytes.15 ^= UInt8(number & 0xFF)
        return UUID(uuid: bytes)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case habitID = "habit_id"
        case day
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
        try c.encode(habitID, forKey: .habitID)
        try c.encode(day, forKey: .day)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

/// Kalendertage als Text, z. B. "2026-12-25".
public enum StudyDay {
    public static func string(from date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Der Tag `offset` Tage von `date` entfernt.
    public static func string(offset: Int, from date: Date = Date(), calendar: Calendar = .current) -> String {
        string(from: calendar.date(byAdding: .day, value: offset, to: date) ?? date, calendar: calendar)
    }

    /// Serie: wie viele Tage in Folge abgehakt. Heute darf noch offen sein,
    /// damit die Serie nicht morgens schon auf 0 steht.
    public static func streak(checked: Set<String>, now: Date = Date(), calendar: Calendar = .current) -> Int {
        var offset = checked.contains(string(from: now, calendar: calendar)) ? 0 : -1
        var count = 0
        while checked.contains(string(offset: offset, from: now, calendar: calendar)) {
            count += 1
            offset -= 1
        }
        return count
    }
}
