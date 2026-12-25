import Foundation

/// Was sich auf einer Seite geändert hat. Die verlässliche Fassung bleibt die
/// gesicherte Datei; das hier ist die schnelle Vorschau für andere Geräte.
public struct PageDelta: Equatable, Sendable {
    public var upsertedStrokes: [Stroke] = []
    public var removedStrokes: [UUID] = []
    public var upsertedElements: [PageElement] = []
    public var removedElements: [UUID] = []

    public init() {}

    public var isEmpty: Bool {
        upsertedStrokes.isEmpty && removedStrokes.isEmpty && upsertedElements.isEmpty && removedElements.isEmpty
    }

    public static func diff(from old: PageContent, to new: PageContent) -> PageDelta {
        var delta = PageDelta()
        let oldStrokes = Dictionary(old.strokes.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        delta.upsertedStrokes = new.strokes.filter { oldStrokes[$0.id] != $0 }
        let newStrokeIDs = Set(new.strokes.map(\.id))
        delta.removedStrokes = old.strokes.map(\.id).filter { !newStrokeIDs.contains($0) }

        let oldElements = Dictionary(old.elements.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        delta.upsertedElements = new.elements.filter { oldElements[$0.id] != $0 }
        let newElementIDs = Set(new.elements.map(\.id))
        delta.removedElements = old.elements.map(\.id).filter { !newElementIDs.contains($0) }
        return delta
    }

    public func applied(to content: PageContent) -> PageContent {
        PageContent(
            strokes: Self.apply(upsertedStrokes, removing: removedStrokes, to: content.strokes),
            elements: Self.apply(upsertedElements, removing: removedElements, to: content.elements))
    }

    private static func apply<Item: Identifiable>(
        _ upserted: [Item], removing removed: [UUID], to items: [Item]
    ) -> [Item] where Item.ID == UUID {
        let gone = Set(removed)
        let changes = Dictionary(upserted.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let known = Set(items.map(\.id))
        let kept = items.filter { !gone.contains($0.id) }.map { changes[$0.id] ?? $0 }
        return kept + upserted.filter { !known.contains($0.id) && !gone.contains($0.id) }
    }
}

extension PageDelta: Codable {
    private enum CodingKeys: String, CodingKey {
        case strokes, removedStrokes, elements, removedElements
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        upsertedStrokes = try InkCodec.decode(c.decode(Data.self, forKey: .strokes))
        removedStrokes = try c.decode([UUID].self, forKey: .removedStrokes)
        upsertedElements = try c.decode([PageElement].self, forKey: .elements)
        removedElements = try c.decode([UUID].self, forKey: .removedElements)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        // Striche im platzsparenden Binärformat statt als langes JSON.
        try c.encode(InkCodec.encode(upsertedStrokes), forKey: .strokes)
        try c.encode(removedStrokes, forKey: .removedStrokes)
        try c.encode(upsertedElements, forKey: .elements)
        try c.encode(removedElements, forKey: .removedElements)
    }
}

/// Wo ein Gerät gerade ist.
public struct LivePosition: Codable, Equatable, Sendable {
    public var deviceName: String
    public var notebookID: UUID?
    public var pageID: UUID?
    /// In den letzten Sekunden wurde geschrieben.
    public var isWriting: Bool

    public init(deviceName: String, notebookID: UUID? = nil, pageID: UUID? = nil, isWriting: Bool = false) {
        self.deviceName = deviceName
        self.notebookID = notebookID
        self.pageID = pageID
        self.isWriting = isWriting
    }
}

/// Eine Nachricht zwischen den eigenen Geräten.
public struct LiveMessage: Codable, Equatable, Sendable {
    public enum Body: Codable, Equatable, Sendable {
        /// „Ich bin da“: Die anderen melden sich sofort zurück.
        case hello(LivePosition)
        case position(LivePosition)
        /// Fertige Änderung auf einer Seite.
        case pageDelta(pageID: UUID, delta: PageDelta)
        /// Strich, der gerade entsteht.
        case liveStroke(pageID: UUID, data: Data)
        /// Etwas wurde gespeichert: jetzt abgleichen.
        case changed
        case goodbye
    }

    /// Größer nimmt der Kanal nicht zuverlässig an. Dann reicht der normale Abgleich.
    public static let maxBytes = 200_000

    public var deviceID: UUID
    public var body: Body

    public init(deviceID: UUID, body: Body) {
        self.deviceID = deviceID
        self.body = body
    }
}

/// Die anderen Geräte, die gerade online sind.
public struct LivePeers: Equatable, Sendable {
    public struct Peer: Identifiable, Equatable, Sendable {
        public let id: UUID
        public var position: LivePosition
        public var lastSeen: Date
    }

    /// Ohne Lebenszeichen so lange gilt ein Gerät als weg (es meldet sich alle 10 s).
    public static let timeout: TimeInterval = 25

    public private(set) var peers: [Peer] = []

    public init() {}

    public mutating func update(_ id: UUID, position: LivePosition, at now: Date) {
        if let index = peers.firstIndex(where: { $0.id == id }) {
            peers[index].position = position
            peers[index].lastSeen = now
        } else {
            peers.append(Peer(id: id, position: position, lastSeen: now))
        }
    }

    public mutating func remove(_ id: UUID) {
        peers.removeAll { $0.id == id }
    }

    public mutating func removeExpired(at now: Date) {
        peers.removeAll { now.timeIntervalSince($0.lastSeen) > Self.timeout }
    }
}
