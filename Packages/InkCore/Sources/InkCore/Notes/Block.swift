import Foundation

/// Ein Block im Notizen-Editor (wie bei Notion: jede Zeile/Absatz ist ein Block).
///
/// `text` enthält Inline-Markdown (`**fett**`, `*kursiv*`, `` `code` ``,
/// `[Link](url)`). Das hält das Modell klein: Formatierung innerhalb einer
/// Zeile braucht keine eigene Struktur, und SwiftUI kann Inline-Markdown über
/// `AttributedString(markdown:)` direkt darstellen.
///
/// JSON-Form (so steht es in `notes.blocks`):
/// ```json
/// {"id":"…","type":"todo","text":"Milch kaufen","checked":false,"indent":0}
/// ```
/// Flach statt verschachtelt, damit es auch in SQL (`blocks->0->>'type'`) und
/// für andere Clients leicht lesbar ist.
public struct Block: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var kind: Kind
    public var text: String
    /// Einrückung für Listen (0 = keine). Bei anderen Typen immer 0.
    public var indent: Int

    public init(id: UUID = UUID(), _ kind: Kind, text: String = "", indent: Int = 0) {
        self.id = id
        self.kind = kind
        self.text = text
        self.indent = kind.isListItem ? max(0, min(indent, Block.maxIndent)) : 0
    }

    public static let maxIndent = 6

    public enum Kind: Hashable, Sendable {
        case paragraph
        case heading(level: Int)          // 1...3
        case bulletedListItem
        case numberedListItem
        case todo(checked: Bool)
        case quote
        case code(language: String?)
        case divider
        /// Bild in Storage (Bucket "images"); `text` ist der Alternativtext.
        case image(storagePath: String)
        /// Typ, den diese App-Version nicht kennt (z. B. von einer neueren
        /// Version auf dem anderen Gerät). Wird unverändert zurückgeschrieben,
        /// damit beim Sync nichts verloren geht.
        case unknown(type: String, raw: [String: JSONValue])

        public var isListItem: Bool {
            switch self {
            case .bulletedListItem, .numberedListItem, .todo: true
            default: false
            }
        }

        /// Hat der Block editierbaren Text?
        public var hasText: Bool {
            switch self {
            case .divider, .unknown: false
            default: true
            }
        }

        /// Blöcke, die man nur als Ganzes auswählen/löschen kann.
        public var isAtomic: Bool {
            switch self {
            case .divider, .image, .unknown: true
            default: false
            }
        }

        var typeName: String {
            switch self {
            case .paragraph: "paragraph"
            case .heading: "heading"
            case .bulletedListItem: "bulleted"
            case .numberedListItem: "numbered"
            case .todo: "todo"
            case .quote: "quote"
            case .code: "code"
            case .divider: "divider"
            case .image: "image"
            case .unknown(let type, _): type
            }
        }
    }
}

// MARK: - Codable (flaches JSON)

extension Block: Codable {
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: JSONValue].self)

        guard let idString = raw["id"]?.stringValue, let id = UUID(uuidString: idString) else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "Block ohne gültige id"))
        }
        let type = raw["type"]?.stringValue ?? "paragraph"
        let text = raw["text"]?.stringValue ?? ""
        let indent = raw["indent"]?.intValue ?? 0

        let kind: Kind
        switch type {
        case "paragraph": kind = .paragraph
        case "heading": kind = .heading(level: max(1, min(raw["level"]?.intValue ?? 1, 3)))
        case "bulleted": kind = .bulletedListItem
        case "numbered": kind = .numberedListItem
        case "todo": kind = .todo(checked: raw["checked"]?.boolValue ?? false)
        case "quote": kind = .quote
        case "code": kind = .code(language: raw["language"]?.stringValue)
        case "divider": kind = .divider
        case "image":
            if let path = raw["path"]?.stringValue {
                kind = .image(storagePath: path)
            } else {
                kind = .unknown(type: type, raw: raw)
            }
        default: kind = .unknown(type: type, raw: raw)
        }
        self.init(id: id, kind, text: text, indent: indent)
    }

    public func encode(to encoder: any Encoder) throws {
        var object: [String: JSONValue]
        switch kind {
        case .unknown(_, let raw):
            object = raw // unverändert durchreichen
        default:
            object = [
                "id": .string(id.uuidString.lowercased()),
                "type": .string(kind.typeName),
                "text": .string(text),
            ]
            if indent > 0 { object["indent"] = .number(Double(indent)) }
            switch kind {
            case .heading(let level): object["level"] = .number(Double(level))
            case .todo(let checked): object["checked"] = .bool(checked)
            case .code(let language): if let language { object["language"] = .string(language) }
            case .image(let path): object["path"] = .string(path)
            default: break
            }
        }
        var c = encoder.singleValueContainer()
        try c.encode(object)
    }
}
