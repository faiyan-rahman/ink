import Foundation

/// Register und Lesezeichen eines Notizbuchs.
public enum NotebookIndex {
    public struct Entry: Identifiable, Equatable, Sendable {
        public let id: UUID
        /// Wie in der App: Ein Deckblatt zählt nicht, die erste Seite ist immer 1.
        public let pageNumber: Int
        public let title: String?
        public let isBookmarked: Bool

        /// Für Listen: der Kapitelname, sonst die Seitenzahl.
        public var label: String { title ?? "Seite \(pageNumber)" }
    }

    /// Alle Seiten mit Kapitelname oder Lesezeichen, in Seitenreihenfolge.
    /// - Parameter pages: nach Reihenfolge sortiert, ein Deckblatt zuerst.
    public static func entries(in pages: [Page]) -> [Entry] {
        let firstNumber = hasCover(pages) ? 0 : 1
        return pages.enumerated().compactMap { index, page in
            guard page.template != PaperSpec.coverTemplate,
                  page.sectionTitle != nil || page.isBookmarked
            else { return nil }
            return Entry(id: page.id, pageNumber: index + firstNumber, title: page.sectionTitle, isBookmarked: page.isBookmarked)
        }
    }

    /// PDF-Notizbücher haben kein Deckblatt.
    public static func hasCover(_ pages: [Page]) -> Bool {
        pages.first?.template == PaperSpec.coverTemplate
    }

    /// Anzeige der aktuellen Seite, z. B. „Seite 3 von 12“.
    public static func pageLabel(index: Int, pages: [Page]) -> String {
        let cover = hasCover(pages)
        if cover, index == 0 { return "Deckblatt" }
        let number = cover ? index : index + 1
        return "Seite \(number) von \(max(1, cover ? pages.count - 1 : pages.count))"
    }

    public static func sections(in pages: [Page]) -> [Entry] {
        entries(in: pages).filter { $0.title != nil }
    }

    public static func bookmarks(in pages: [Page]) -> [Entry] {
        entries(in: pages).filter(\.isBookmarked)
    }

    /// Kapitelname, wie er gespeichert wird. Leer = kein Kapitel.
    public static func cleanedTitle(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(200))
    }

    /// Dateiname für den Export, ohne Zeichen, die Dateisysteme ablehnen.
    public static func pdfFileName(title: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.newlines).union(.controlCharacters)
        let cleaned = title.components(separatedBy: forbidden).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".")))
        return (cleaned.isEmpty ? "Notizbuch" : String(cleaned.prefix(100))) + ".pdf"
    }
}
