import Foundation
import Testing
@testable import InkCore

@Suite("Last-Writer-Wins")
struct ConflictResolutionTests {

    /// Eine Seite, wie sie nach dem ersten Upload auf beiden Geräten liegt.
    private func syncedPage(version: Int64 = 3) -> Page {
        var page = Page(ownerID: Fixture.userA, notebookID: UUID(), now: Fixture.t0)
        page.version = version
        return page
    }

    @Test("Neue Zeile → einfügen")
    func newRecord() {
        let page = Page(ownerID: Fixture.userA, notebookID: UUID(), now: Fixture.t0)
        #expect(LastWriterWins.decide(local: page, server: nil) == .push(page, expectedVersion: nil))
    }

    @Test("Server unverändert → fast-forward")
    func fastForward() {
        let server = syncedPage()
        var local = server
        local.template = "grid"
        local.touch(at: Fixture.t(10))
        #expect(LastWriterWins.decide(local: local, server: server) == .push(local, expectedVersion: 3))
    }

    @Test("Konflikt, lokal später geändert → lokal gewinnt, auf Serverversion rebased")
    func localWins() {
        let base = syncedPage()
        var server = base
        server.template = "lined"
        server.clientUpdatedAt = Fixture.t(5)
        server.version = 4

        var local = base
        local.template = "grid"
        local.touch(at: Fixture.t(9))

        guard case .push(let pushed, let expected) = LastWriterWins.decide(local: local, server: server) else {
            Issue.record("Lokal hätte gewinnen müssen"); return
        }
        #expect(pushed.template == "grid")
        #expect(pushed.version == 4)
        #expect(expected == 4)
    }

    @Test("Konflikt, Server später geändert → Server gewinnt")
    func serverWins() {
        let base = syncedPage()
        var server = base
        server.template = "lined"
        server.clientUpdatedAt = Fixture.t(20)
        server.version = 4

        var local = base
        local.template = "grid"
        local.touch(at: Fixture.t(9))

        #expect(LastWriterWins.decide(local: local, server: server) == .acceptServer(server))
    }

    @Test("Gleichstand → Server gewinnt (alle Geräte entscheiden gleich)")
    func tieGoesToServer() {
        let base = syncedPage(version: 3) // EINE Seite – sonst verschiedene IDs
        var server = base
        server.version = 4
        server.template = "lined"
        server.clientUpdatedAt = Fixture.t(5)
        var local = base
        local.template = "grid"
        local.clientUpdatedAt = Fixture.t(5)
        #expect(LastWriterWins.decide(local: local, server: server) == .acceptServer(server))
    }

    @Test("Upload war schon durch, nur die Antwort ging verloren → nichts tun")
    func lostResponse() {
        var local = Page(ownerID: Fixture.userA, notebookID: UUID(), now: Fixture.t0) // version 0
        local.template = "grid"
        var server = local
        server.version = 1                       // Server hat es angenommen
        server.updatedAt = Fixture.t(1)
        #expect(LastWriterWins.decide(local: local, server: server) == .upToDate)
    }

    @Test("Löschen ist auch nur eine Änderung")
    func deleteVsEdit() {
        let base = syncedPage()
        var deletedLocally = base
        deletedLocally.softDelete(at: Fixture.t(30))
        var editedOnServer = base
        editedOnServer.template = "dotted"
        editedOnServer.clientUpdatedAt = Fixture.t(10)
        editedOnServer.version = 4

        guard case .push(let pushed, _) = LastWriterWins.decide(local: deletedLocally, server: editedOnServer) else {
            Issue.record("Spätere Löschung hätte gewinnen müssen"); return
        }
        #expect(pushed.isDeleted)
    }

    @Test("winner() wählt den späteren Stand")
    func winner() {
        var a = syncedPage(); a.clientUpdatedAt = Fixture.t(1)
        var b = a; b.clientUpdatedAt = Fixture.t(2); b.template = "grid"
        #expect(LastWriterWins.winner(a, b) == b)
        #expect(LastWriterWins.winner(b, a) == b)
    }
}

@Suite("Storage-Pfade & Realtime-Topics")
struct StoragePathTests {

    @Test("Pfade beginnen mit der kleingeschriebenen User-ID")
    func lowercased() {
        let page = UUID(uuidString: "DDDDDDDD-0000-4000-8000-00000000000A")!
        let path = StoragePath.drawing(ownerID: Fixture.userA, pageID: page)
        #expect(path.bucket == .drawings)
        #expect(path.path == "aaaaaaaa-0000-4000-8000-000000000001/dddddddd-0000-4000-8000-00000000000a.drawing")
        #expect(StoragePath.isOwned(path.path, by: Fixture.userA))
        #expect(!StoragePath.isOwned(path.path, by: Fixture.userB))
    }

    @Test("Modelle bauen ihre Pfade selbst richtig")
    func modelPaths() {
        let pdf = PDFDocumentRecord(ownerID: Fixture.userA, fileName: "a.pdf", pageCount: 1, byteSize: 1)
        #expect(StoragePath.isOwned(pdf.storagePath, by: Fixture.userA))
        #expect(pdf.storagePath.hasSuffix(".pdf"))

        let font = FontAsset(ownerID: Fixture.userA, familyName: "X", displayName: "X", postScriptName: "X", format: .otf)
        #expect(font.storagePath.hasSuffix(".otf"))
    }

    @Test("Realtime-Topic einer Seite")
    func topic() {
        let id = UUID(uuidString: "DDDDDDDD-0000-4000-8000-00000000000A")!
        #expect(RealtimeTopic.page(id) == "page:dddddddd-0000-4000-8000-00000000000a")
    }
}

@Suite("Sortier-Index")
struct SortIndexTests {

    @Test func between() {
        #expect(SortIndex.between(nil, nil) == 0)
        #expect(SortIndex.between(1024, nil) == 2048)
        #expect(SortIndex.between(nil, 0) == -1024)
        #expect(SortIndex.between(0, 1024) == 512)
    }

    @Test func insertion() {
        let sorted = [0.0, 1024, 2048]
        #expect(SortIndex.forInsertion(at: 0, in: sorted) == -1024)
        #expect(SortIndex.forInsertion(at: 1, in: sorted) == 512)
        #expect(SortIndex.forInsertion(at: 3, in: sorted) == 3072)
    }

    @Test("Nach vielen Einfügungen an derselben Stelle wird neu verteilt")
    func rebalance() {
        var a = 0.0
        let b = 1024.0
        for _ in 0..<60 { a = SortIndex.between(a, b) }
        #expect(SortIndex.needsRebalance([a, b]))
        #expect(SortIndex.rebalanced(count: 3) == [0, 1024, 2048])
    }
}

@Suite("InMemoryRepository")
struct InMemoryRepositoryTests {

    @Test("Speichern, Abfragen, Soft-Delete")
    func crud() async throws {
        let repo = InMemoryRepository<Folder>()
        let root = Folder(ownerID: Fixture.userA, name: "Uni", sortIndex: 1)
        let sub = Folder(ownerID: Fixture.userA, parentID: root.id, name: "Mathe")
        await repo.save(root)
        await repo.save(sub)

        #expect(try await repo.children(of: nil).map(\.name) == ["Uni"])
        #expect(try await repo.children(of: root.id).map(\.name) == ["Mathe"])

        try await repo.delete(id: sub.id)
        #expect(try await repo.children(of: root.id).isEmpty)
        #expect(await repo.allIncludingDeleted().count == 2) // nur Soft-Delete
    }

    @Test("observeAll liefert Anfangsstand und Änderungen")
    func observe() async throws {
        let repo = InMemoryRepository<Note>()
        var iterator = repo.observeAll().makeAsyncIterator()

        let first = await iterator.next()
        #expect(first?.isEmpty == true)

        await repo.save(Note(ownerID: Fixture.userA, title: "Neu"))
        let second = await iterator.next()
        #expect(second?.map(\.title) == ["Neu"])
    }

    @Test("Kalender: Termine im Zeitraum")
    func calendarRange() async throws {
        let repo = InMemoryRepository<CalendarEvent>()
        let inside = CalendarEvent(ownerID: Fixture.userA, title: "drin",
                                   startsAt: Fixture.t(3600), endsAt: Fixture.t(7200))
        let outside = CalendarEvent(ownerID: Fixture.userA, title: "draußen",
                                    startsAt: Fixture.t(90_000), endsAt: Fixture.t(93_600))
        await repo.save(inside)
        await repo.save(outside)
        let day = DateInterval(start: Fixture.t0, duration: 86_400)
        #expect(try await repo.events(in: day).map(\.title) == ["drin"])
    }

    @Test("Repositories.inMemory() lässt sich über die Protokolle benutzen")
    func existentials() async throws {
        let repos = Repositories.inMemory()
        let nb = Notebook(ownerID: Fixture.userA, title: "Physik")
        try await repos.notebooks.save(nb)
        try await repos.pages.save(Page(ownerID: Fixture.userA, notebookID: nb.id, sortIndex: 1))
        try await repos.pages.save(Page(ownerID: Fixture.userA, notebookID: nb.id, sortIndex: 0))
        let pages = try await repos.pages.pages(inNotebook: nb.id)
        #expect(pages.map(\.sortIndex) == [0, 1])
    }
}
