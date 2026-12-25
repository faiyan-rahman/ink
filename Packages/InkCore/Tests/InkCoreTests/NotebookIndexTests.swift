import Foundation
import Testing
@testable import InkCore

@Suite("Register und Lesezeichen")
struct NotebookIndexTests {
    private func page(_ template: String = "blank", title: String? = nil, bookmarked: Bool = false) -> Page {
        var page = Page(ownerID: Fixture.userA, notebookID: UUID(), template: template, now: Fixture.t0)
        page.sectionTitle = title
        page.isBookmarked = bookmarked
        return page
    }

    @Test("Seiten, die vor dem Update gespeichert wurden, bleiben lesbar")
    func oldStoredPage() throws {
        let data = try JSONEncoder().encode(page())
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["section_title"] = nil
        object["bookmarked"] = nil
        let old = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(Page.self, from: old)
        #expect(decoded.sectionTitle == nil)
        #expect(decoded.isBookmarked == false)
    }

    @Test("Beide Felder gehen unter dem Spaltennamen zum Server, auch leer")
    func columns() throws {
        let json = try Fixture.jsonObject(page(title: "Kapitel 1", bookmarked: true))
        #expect(json["section_title"] as? String == "Kapitel 1")
        #expect(json["bookmarked"] as? Bool == true)

        let empty = try Fixture.jsonObject(page())
        #expect(empty["section_title"] is NSNull)
        #expect(empty["bookmarked"] as? Bool == false)
    }

    @Test("Ein Lesezeichen lässt sich wieder entfernen")
    func toggleBookmark() {
        var subject = page()
        subject.isBookmarked = true
        #expect(subject.isBookmarked)
        subject.isBookmarked = false
        #expect(!subject.isBookmarked)
    }

    @Test("Register nennt Kapitel mit der Seitenzahl aus der App, ohne Deckblatt")
    func sections() {
        let pages = [
            page(PaperSpec.coverTemplate, title: "Zählt nicht", bookmarked: true),
            page(title: "Einführung"),
            page(),
            page(title: "Kapitel 2", bookmarked: true),
            page(bookmarked: true),
        ]
        #expect(NotebookIndex.sections(in: pages).map(\.pageNumber) == [1, 3])
        #expect(NotebookIndex.sections(in: pages).map(\.label) == ["Einführung", "Kapitel 2"])
        #expect(NotebookIndex.bookmarks(in: pages).map(\.pageNumber) == [3, 4])
        #expect(NotebookIndex.bookmarks(in: pages).map(\.label) == ["Kapitel 2", "Seite 4"])
        #expect(NotebookIndex.entries(in: pages).count == 3)
    }

    @Test("Kapitelname: leer heißt kein Kapitel, sehr lang wird gekürzt")
    func titles() {
        #expect(NotebookIndex.cleanedTitle("   ") == nil)
        #expect(NotebookIndex.cleanedTitle("  Mathe ") == "Mathe")
        #expect(NotebookIndex.cleanedTitle(String(repeating: "a", count: 300))?.count == 200)
    }

    @Test("Dateiname ohne verbotene Zeichen, nie leer")
    func fileNames() {
        #expect(NotebookIndex.pdfFileName(title: "Mathe") == "Mathe.pdf")
        #expect(NotebookIndex.pdfFileName(title: "Ana/Geo: 2.") == "Ana Geo  2.pdf")
        #expect(NotebookIndex.pdfFileName(title: " // ") == "Notizbuch.pdf")
    }
}
