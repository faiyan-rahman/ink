import Foundation
import Testing
@testable import InkCore

@Suite("PDF-Suche und Katalog")
struct PDFSearchTests {
    @Test("Treffer durchblättern läuft im Kreis, in beide Richtungen")
    func cursor() {
        var cursor = SearchCursor(count: 3)
        #expect(cursor.label == "1 von 3")
        cursor.next(); cursor.next(); cursor.next()
        #expect(cursor.index == 0)
        cursor.previous()
        #expect(cursor.index == 2)
        #expect(cursor.label == "3 von 3")
    }

    @Test("Ohne Treffer passiert nichts")
    func emptyCursor() {
        var cursor = SearchCursor(count: 0)
        cursor.next()
        cursor.previous()
        #expect(cursor.index == 0)
        #expect(cursor.label == "Keine Treffer")
    }

    @Test("Suchbegriffe: zu kurz zählt nicht, Leerzeichen außen fallen weg")
    func query() {
        #expect(PDFSearchText.cleanedQuery("  Integral ") == "Integral")
        #expect(PDFSearchText.cleanedQuery(" a ") == nil)
        #expect(PDFSearchText.cleanedQuery("") == nil)
    }

    @Test("Vorschau: kurze Zeile bleibt, lange wird rund um den Treffer gekürzt")
    func snippets() {
        #expect(PDFSearchText.snippet("Das   Integral\nist", around: "Integral") == "Das Integral ist")
        let long = String(repeating: "wort ", count: 60) + "Integral" + String(repeating: " wort", count: 60)
        let snippet = PDFSearchText.snippet(long, around: "integral", maximum: 60)
        #expect(snippet.contains("Integral"))
        #expect(snippet.hasPrefix("…"))
        #expect(snippet.hasSuffix("…"))
    }

    @Test("Vorschau schneidet am Ende nicht über den Text hinaus")
    func snippetAtEnd() {
        let long = String(repeating: "wort ", count: 40) + "Ende"
        let snippet = PDFSearchText.snippet(long, around: "Ende", maximum: 30)
        #expect(snippet.hasSuffix("Ende"))
    }

    private func card(owner: UUID, published: Bool) -> Collectible {
        Collectible(ownerID: owner, kind: .card, title: "x", imageID: UUID(), isPublished: published, now: Fixture.t0)
    }

    @Test("Gezogen wird nur, was veröffentlicht ist, auch für den Admin")
    func drawable() {
        let items = [card(owner: Fixture.userA, published: true), card(owner: Fixture.userA, published: false)]
        #expect(CollectibleCatalog.drawable(items).count == 1)
    }

    @Test("Benutzer sehen nur den Katalog, Admins zusätzlich ihre Entwürfe")
    func visibility() {
        let published = card(owner: Fixture.userA, published: true)
        let draft = card(owner: Fixture.userA, published: false)
        let oldPrivate = card(owner: Fixture.userB, published: false)
        let all = [published, draft, oldPrivate]
        #expect(CollectibleCatalog.visible(all, isAdmin: false, userID: Fixture.userB).map(\.id) == [published.id])
        #expect(CollectibleCatalog.visible(all, isAdmin: true, userID: Fixture.userA).map(\.id) == [published.id, draft.id])
    }
}
