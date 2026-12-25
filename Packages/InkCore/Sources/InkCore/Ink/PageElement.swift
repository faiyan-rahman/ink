import Foundation

/// Etwas, das frei auf einer Seite liegt: Textblase, Haftnotiz, Emoji-Sticker oder
/// Bild. Auch eigene Sticker sind Bilder, nur eben ausgeschnitten.
public struct PageElement: Identifiable, Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case text, sticker, image, note
    }

    public var id: UUID
    public var kind: Kind
    public var text: String
    /// Mittelpunkt auf der Seite, in Punkten.
    public var x: Double
    public var y: Double
    /// Breite des Textes (Sticker sind so breit wie ihr Emoji).
    public var width: Double
    /// Drehung in Radiant.
    public var rotation: Double
    /// Kennung der Schrift (siehe `ElementStyle` in InkApp).
    public var font: String
    public var size: Double
    /// Schriftstärke: 0 (dünn) … `maxWeight` (sehr fett).
    public var weight: Int
    public var color: InkColor
    /// Farbe der Blase. `nil` = nur Text, ohne Blase.
    public var background: InkColor?
    /// Nur bei Bildern: welches Bild (siehe `ImageAssetStore`).
    public var imageID: UUID?
    /// Nur bei Bildern: Höhe ÷ Breite.
    public var aspect: Double?

    /// Enthält Text, den man schreiben kann.
    public var isText: Bool { kind == .text || kind == .note }

    public static let maxWeight = 5
    public static let minTextWidth = 60.0
    public static let sizeRange = 8.0...400.0

    public init(
        id: UUID = UUID(),
        kind: Kind = .text,
        text: String = "",
        x: Double = 0,
        y: Double = 0,
        width: Double = 240,
        rotation: Double = 0,
        font: String = "sf",
        size: Double = 18,
        weight: Int = 1,
        color: InkColor = .ink,
        background: InkColor? = nil,
        imageID: UUID? = nil,
        aspect: Double? = nil
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.x = x
        self.y = y
        self.width = width
        self.rotation = rotation
        self.font = font
        self.size = size
        self.weight = weight
        self.color = color
        self.background = background
        self.imageID = imageID
        self.aspect = aspect
    }

    /// Schrift, Größe, Stärke und Farben von `style` übernehmen.
    public func withStyle(of style: PageElement) -> PageElement {
        var copy = self
        copy.font = style.font
        copy.size = style.size
        copy.weight = style.weight
        copy.color = style.color
        copy.background = style.background
        return copy
    }
}

/// Alles, was auf einer Seite gespeichert wird.
public struct PageContent: Hashable, Sendable {
    public var strokes: [Stroke]
    public var elements: [PageElement]

    public init(strokes: [Stroke] = [], elements: [PageElement] = []) {
        self.strokes = strokes
        self.elements = elements
    }

    /// Alles aus beiden Ständen; dieselbe ID zählt nur einmal, die lokale gewinnt.
    public static func merged(remote: PageContent, local: PageContent) -> PageContent {
        PageContent(
            strokes: union(remote: remote.strokes, local: local.strokes),
            elements: union(remote: remote.elements, local: local.elements))
    }

    static func union<Item: Identifiable>(remote: [Item], local: [Item]) -> [Item] where Item.ID == UUID {
        let localByID = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let remoteIDs = Set(remote.map(\.id))
        return remote.map { localByID[$0.id] ?? $0 } + local.filter { !remoteIDs.contains($0.id) }
    }

    /// Anzahl aller Striche und Elemente.
    public var itemCount: Int { strokes.count + elements.count }
}
