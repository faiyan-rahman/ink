import Foundation

/// Das Jahresbild der Gewohnheiten: Wie viel wurde an einem Tag geschafft?
public enum HabitYear {
    public struct Tracked: Equatable, Sendable {
        public let id: UUID
        /// Ab diesem Tag zählt die Gewohnheit.
        public let startDay: String

        public init(id: UUID, startDay: String) {
            self.id = id
            self.startDay = startDay
        }
    }

    /// Anteil der geschafften Gewohnheiten an einem Tag (0…1). `nil` = es gab noch keine.
    /// Eine später angelegte Gewohnheit macht frühere Tage nicht rückwirkend schlechter.
    public static func fraction(day: String, habits: [Tracked], checks: [UUID: Set<String>]) -> Double? {
        var total = 0, done = 0
        for habit in habits {
            let checked = checks[habit.id]?.contains(day) ?? false
            guard habit.startDay <= day || checked else { continue }
            total += 1
            if checked { done += 1 }
        }
        return total == 0 ? nil : Double(done) / Double(total)
    }

    /// Farbstufe eines Tages: 0 = nichts, 4 = alles geschafft.
    public static func level(_ fraction: Double?) -> Int {
        guard let fraction, fraction > 0 else { return 0 }
        if fraction >= 1 { return 4 }
        if fraction >= 2.0 / 3 { return 3 }
        if fraction >= 1.0 / 3 { return 2 }
        return 1
    }

    /// Alle Tage eines Monats als "yyyy-MM-dd".
    public static func days(year: Int, month: Int, calendar: Calendar = .current) -> [String] {
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = calendar.range(of: .day, in: .month, for: first)
        else { return [] }
        return range.map { String(format: "%04d-%02d-%02d", year, month, $0) }
    }

    /// Tage eines Jahres, an denen alles geschafft wurde.
    public static func perfectDays(year: Int, habits: [Tracked], checks: [UUID: Set<String>], calendar: Calendar = .current) -> Int {
        (1...12).reduce(0) { count, month in
            count + days(year: year, month: month, calendar: calendar)
                .filter { fraction(day: $0, habits: habits, checks: checks) == 1 }.count
        }
    }
}

/// Welche Termine eine Erinnerung bekommen.
public enum ReminderPlan {
    /// iOS erlaubt 64 wartende Erinnerungen; zwei sind für Karten und Gewohnheiten reserviert.
    public static let maximumEvents = 60

    public struct Trigger: Equatable, Sendable {
        public let eventID: UUID
        public let fireDate: Date
        public let title: String
    }

    public static func triggers(events: [CalendarEvent], leadMinutes: Int, now: Date = Date()) -> [Trigger] {
        events
            .filter { !$0.isDeleted }
            .map { Trigger(eventID: $0.id, fireDate: $0.startsAt.addingTimeInterval(-Double(leadMinutes) * 60), title: $0.title) }
            .filter { $0.fireDate > now }
            .sorted { $0.fireDate < $1.fireDate }
            .prefix(maximumEvents)
            .map { $0 }
    }
}

extension CalendarEvent {
    /// Eine Prüfung: wird im Lernplan hervorgehoben und heruntergezählt.
    public static let examColor = "exam"

    public var isExam: Bool { color == Self.examColor }
}

/// Selbst gezogene Verbindung auf der Wissenskarte.
public struct KnowledgeLink: SyncableRecord {
    public static let tableName = "knowledge_links"

    public let id: UUID
    public let ownerID: UUID
    public var fromID: UUID
    public var toID: UUID
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(ownerID: UUID, fromID: UUID, toID: UUID, now: Date = Date()) {
        id = Self.id(fromID, toID)
        self.ownerID = ownerID
        self.fromID = fromID
        self.toID = toID
        createdAt = now
        updatedAt = now
        clientUpdatedAt = now
        version = 0
        deletedAt = nil
    }

    /// Dieselbe ID für A–B und B–A: So entsteht eine Verbindung nie doppelt.
    public static func id(_ a: UUID, _ b: UUID) -> UUID {
        var x = a.uuid
        let y = b.uuid
        x.0 ^= y.0; x.1 ^= y.1; x.2 ^= y.2; x.3 ^= y.3; x.4 ^= y.4; x.5 ^= y.5; x.6 ^= y.6; x.7 ^= y.7
        x.8 ^= y.8; x.9 ^= y.9; x.10 ^= y.10; x.11 ^= y.11; x.12 ^= y.12; x.13 ^= y.13; x.14 ^= y.14; x.15 ^= y.15
        return UUID(uuid: x)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case fromID = "from_id"
        case toID = "to_id"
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
        try c.encode(fromID, forKey: .fromID)
        try c.encode(toID, forKey: .toID)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

/// Die Wissenskarte: alles, was gelernt wird, als Netz.
public struct KnowledgeGraph: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case planet, notebook, chapter, deck
    }

    public struct Node: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let kind: Kind
        public let title: String
        /// Das Notizbuch, das ein Antippen öffnet (Notizbuch oder Kapitel).
        public let notebookID: UUID?
    }

    public struct Edge: Equatable, Hashable, Sendable {
        public let from: UUID
        public let to: UUID
        /// Selbst gezogen, im Gegensatz zur Ordnung aus der Bibliothek.
        public let isManual: Bool
    }

    public private(set) var nodes: [Node] = []
    public private(set) var edges: [Edge] = []

    public init(folders: [Folder], notebooks: [Notebook], pages: [Page], decks: [Deck], links: [KnowledgeLink]) {
        for folder in folders {
            nodes.append(Node(id: folder.id, kind: .planet, title: folder.name, notebookID: nil))
            if let parent = folder.parentID { edges.append(Edge(from: parent, to: folder.id, isManual: false)) }
        }
        for notebook in notebooks {
            let title = notebook.title.isEmpty ? "Ohne Titel" : notebook.title
            nodes.append(Node(id: notebook.id, kind: .notebook, title: title, notebookID: notebook.id))
            if let folder = notebook.folderID { edges.append(Edge(from: folder, to: notebook.id, isManual: false)) }
        }
        let known = Set(notebooks.map(\.id))
        for page in pages where known.contains(page.notebookID) {
            guard let title = page.sectionTitle else { continue }
            nodes.append(Node(id: page.id, kind: .chapter, title: title, notebookID: page.notebookID))
            edges.append(Edge(from: page.notebookID, to: page.id, isManual: false))
        }
        for deck in decks {
            nodes.append(Node(id: deck.id, kind: .deck, title: deck.name, notebookID: nil))
        }
        let ids = Set(nodes.map(\.id))
        edges = edges.filter { ids.contains($0.from) && ids.contains($0.to) }
        for link in links where !link.isDeleted && ids.contains(link.fromID) && ids.contains(link.toID) {
            edges.append(Edge(from: link.fromID, to: link.toID, isManual: true))
        }
    }

    /// Ordnet die Punkte wie ein Federnetz: Verbundene ziehen sich an, alle stoßen
    /// sich ab. Gleiche Daten ergeben immer dasselbe Bild.
    public func layout(iterations: Int = 220) -> [UUID: InkPoint] {
        guard !nodes.isEmpty else { return [:] }
        let count = nodes.count
        let index = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($0.element.id, $0.offset) })
        let ideal = 78.0 // dichtes Netz, wie ein Gedankengeflecht
        // Fester Anfang: geordnet nach ID, damit die Reihenfolge der Daten keine Rolle spielt.
        let order = nodes.indices.sorted { nodes[$0].id.uuidString < nodes[$1].id.uuidString }
        var positions = [InkPoint](repeating: .zero, count: count)
        for (rank, node) in order.enumerated() {
            let angle = Double(rank) * 2.39996 // goldener Winkel
            let radius = ideal * (Double(rank) + 1).squareRoot()
            positions[node] = InkPoint(radius * cos(angle), radius * sin(angle))
        }
        let pairs = edges.compactMap { edge -> (Int, Int)? in
            guard let a = index[edge.from], let b = index[edge.to], a != b else { return nil }
            return (a, b)
        }
        var heat = ideal
        for _ in 0..<iterations {
            var forces = [InkPoint](repeating: .zero, count: count)
            for a in 0..<count {
                for b in (a + 1)..<max(a + 1, count) {
                    var delta = positions[a] - positions[b]
                    if delta.length < 0.01 { delta = InkPoint(0.01, 0.01) }
                    let push = delta.normalized * (ideal * ideal / delta.length)
                    forces[a] = forces[a] + push
                    forces[b] = forces[b] - push
                }
            }
            for (a, b) in pairs {
                let delta = positions[a] - positions[b]
                guard delta.length > 0.01 else { continue }
                let pull = delta.normalized * (delta.length * delta.length / ideal)
                forces[a] = forces[a] - pull
                forces[b] = forces[b] + pull
            }
            for i in 0..<count {
                // Leichter Zug zur Mitte, damit Einzelne nicht davontreiben.
                let force = forces[i] - positions[i] * 0.05
                let step = min(force.length, heat)
                positions[i] = positions[i] + force.normalized * step
            }
            heat = max(1, heat * 0.98)
        }
        return Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($0.element.id, positions[$0.offset]) })
    }
}
