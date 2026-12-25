import Foundation

/// Wo man gerade in den Treffern einer Suche steht. Läuft am Ende im Kreis weiter.
public struct SearchCursor: Equatable, Sendable {
    public let count: Int
    public private(set) var index: Int

    public init(count: Int, index: Int = 0) {
        self.count = max(0, count)
        self.index = count > 0 ? min(max(0, index), count - 1) : 0
    }

    public mutating func next() {
        guard count > 0 else { return }
        index = (index + 1) % count
    }

    public mutating func previous() {
        guard count > 0 else { return }
        index = (index + count - 1) % count
    }

    /// Für die Anzeige, z. B. „3 von 17“.
    public var label: String {
        count == 0 ? "Keine Treffer" : "\(index + 1) von \(count)"
    }
}

public enum PDFSearchText {
    /// Nur Suchen, die etwas finden können: ohne Leerzeichen außen, mindestens zwei Zeichen.
    public static func cleanedQuery(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= 2 ? trimmed : nil
    }

    /// Eine Zeile als kurze Vorschau, mit dem Treffer möglichst in der Mitte.
    public static func snippet(_ line: String, around query: String, maximum: Int = 110) -> String {
        let collapsed = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard collapsed.count > maximum else { return collapsed }
        let start: String.Index
        if let match = collapsed.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
            let before = collapsed.distance(from: collapsed.startIndex, to: match.lowerBound)
            let lead = max(0, min(before - maximum / 3, collapsed.count - maximum))
            start = collapsed.index(collapsed.startIndex, offsetBy: lead)
        } else {
            start = collapsed.startIndex
        }
        let end = collapsed.index(start, offsetBy: maximum)
        let body = String(collapsed[start..<end])
        return (start > collapsed.startIndex ? "…" : "") + body + (end < collapsed.endIndex ? "…" : "")
    }
}

/// Was es zu sammeln gibt: nur, was ein Admin veröffentlicht hat.
public enum CollectibleCatalog {
    /// Diese Stücke können aus Päckchen kommen.
    public static func drawable(_ items: [Collectible]) -> [Collectible] {
        items.filter(\.isPublished)
    }

    /// Was man im Album sieht. Admins sehen zusätzlich ihre Entwürfe.
    public static func visible(_ items: [Collectible], isAdmin: Bool, userID: UUID) -> [Collectible] {
        items.filter { $0.isPublished || (isAdmin && $0.ownerID == userID) }
    }
}
