import Foundation
import Testing
@testable import InkCore

// Hinweis: Werte mit `await` erst in eine Konstante holen, dann prüfen –
// das hält die #expect-Makros einfach.

@Suite("Sync-Engine")
struct SyncEngineTests {

    typealias Harness = (engine: SyncEngine<Folder>, store: InMemorySyncStore<Folder>, remote: InMemoryRemoteTable<Folder>)

    private func makeEngine(pageSize: Int = 500, tick: TimeInterval = 1) -> Harness {
        let store = InMemorySyncStore<Folder>()
        let remote = InMemoryRemoteTable<Folder>(startingAt: Fixture.t(1000), tick: tick)
        let engine = SyncEngine<Folder>(store: store, remote: remote, pageSize: pageSize)
        return (engine, store, remote)
    }

    /// Ordner anlegen und einmal hochladen → liegt synchron auf beiden Seiten.
    private func syncedFolder(_ store: InMemorySyncStore<Folder>, _ engine: SyncEngine<Folder>) async throws -> Folder {
        let folder = Folder(ownerID: Fixture.userA, name: "Uni", now: Fixture.t0)
        try await store.saveLocal(folder)
        _ = try await engine.push()
        let entry = await store.entry(id: folder.id)
        return try #require(entry).record
    }

    @Test("Neuer Datensatz wird eingefügt")
    func insertNew() async throws {
        let (engine, store, remote) = makeEngine()
        let folder = Folder(ownerID: Fixture.userA, name: "Uni", now: Fixture.t0)
        try await store.saveLocal(folder)

        let report = try await engine.push()
        #expect(report.pushed == 1)
        #expect(report.failures.isEmpty)

        let server = await remote.row(id: folder.id)
        #expect(server?.version == 1)
        let local = await store.entry(id: folder.id)
        #expect(local?.isDirty == false)
        #expect(local?.record.version == 1)
    }

    @Test("Änderung wird hochgeladen, Version steigt")
    func updateExisting() async throws {
        let (engine, store, remote) = makeEngine()
        var folder = try await syncedFolder(store, engine)
        folder.name = "Uni 2"
        folder.touch(at: Fixture.t(10))
        try await store.saveLocal(folder)

        let report = try await engine.push()
        #expect(report.pushed == 1)
        let server = await remote.row(id: folder.id)
        #expect(server?.version == 2)
        #expect(server?.name == "Uni 2")
    }

    @Test("Antwort verloren → beim nächsten Push kein doppeltes Schreiben")
    func lostResponse() async throws {
        let (engine, store, remote) = makeEngine()
        let folder = Folder(ownerID: Fixture.userA, name: "Uni", now: Fixture.t0)
        try await store.saveLocal(folder)
        await remote.loseNextResponse()

        let first = try await engine.push()
        #expect(first.failures.count == 1)
        let afterFirst = await store.entry(id: folder.id)
        #expect(afterFirst?.isDirty == true)

        let second = try await engine.push()
        #expect(second.alreadyUpToDate == 1)
        let server = await remote.row(id: folder.id)
        #expect(server?.version == 1)
        let afterSecond = await store.entry(id: folder.id)
        #expect(afterSecond?.isDirty == false)
    }

    @Test("Konflikt: anderes Gerät später → Server gewinnt")
    func serverWins() async throws {
        let (engine, store, remote) = makeEngine()
        let base = try await syncedFolder(store, engine)

        var other = base
        other.name = "Vom iPhone"
        other.clientUpdatedAt = Fixture.t(50)
        await remote.simulateOtherDevice(other)

        var mine = base
        mine.name = "Vom iPad"
        mine.touch(at: Fixture.t(20))
        try await store.saveLocal(mine)

        let report = try await engine.push()
        #expect(report.serverWon == 1)
        let local = await store.entry(id: base.id)
        #expect(local?.record.name == "Vom iPhone")
        #expect(local?.isDirty == false)
        #expect(local?.record.version == 2)
    }

    @Test("Konflikt: lokal später → lokal gewinnt")
    func localWins() async throws {
        let (engine, store, remote) = makeEngine()
        let base = try await syncedFolder(store, engine)

        var other = base
        other.name = "Vom iPhone"
        other.clientUpdatedAt = Fixture.t(20)
        await remote.simulateOtherDevice(other)

        var mine = base
        mine.name = "Vom iPad"
        mine.touch(at: Fixture.t(50))
        try await store.saveLocal(mine)

        let report = try await engine.push()
        #expect(report.pushed == 1)
        let server = await remote.row(id: base.id)
        #expect(server?.name == "Vom iPad")
        #expect(server?.version == 3)
        let local = await store.entry(id: base.id)
        #expect(local?.isDirty == false)
    }

    @Test("Löschen wird synchronisiert")
    func softDelete() async throws {
        let (engine, store, remote) = makeEngine()
        var folder = try await syncedFolder(store, engine)
        folder.softDelete(at: Fixture.t(30))
        try await store.saveLocal(folder)

        _ = try await engine.push()
        let server = await remote.row(id: folder.id)
        #expect(server?.isDeleted == true)
    }

    @Test("Offline: Fehler wird gemeldet, Änderung bleibt für später")
    func offline() async throws {
        let (engine, store, remote) = makeEngine()
        let folder = Folder(ownerID: Fixture.userA, name: "Uni", now: Fixture.t0)
        try await store.saveLocal(folder)
        await remote.setOffline(true)

        let report = try await engine.push()
        #expect(report.failures.count == 1)
        let local = await store.entry(id: folder.id)
        #expect(local?.isDirty == true)

        await #expect(throws: SimulatedNetworkError.self) {
            try await engine.pull()
        }

        await remote.setOffline(false)
        let retry = try await engine.push()
        #expect(retry.pushed == 1)
    }

    @Test("Pull holt neue Zeilen und merkt sich den Cursor")
    func pullNewRows() async throws {
        let (engine, store, remote) = makeEngine()
        for i in 0..<3 {
            await remote.simulateOtherDevice(Folder(ownerID: Fixture.userA, name: "F\(i)", now: Fixture.t0))
        }

        let received = try await engine.pull()
        #expect(received == 3)
        let entries = await store.allEntries()
        #expect(entries.count == 3)
        let cursor = await store.cursor()
        #expect(cursor != nil)

        // Nochmal: Überlappung liefert dieselben Zeilen, es entsteht nichts doppelt.
        try await engine.pull()
        let again = await store.allEntries()
        #expect(again.count == 3)
        let dirty = await store.dirtyEntries()
        #expect(dirty.isEmpty)
    }

    @Test("Pull in Seiten")
    func pullPages() async throws {
        let (engine, store, remote) = makeEngine(pageSize: 3)
        for i in 0..<7 {
            await remote.simulateOtherDevice(Folder(ownerID: Fixture.userA, name: "F\(i)", now: Fixture.t0))
        }
        try await engine.pull()
        let entries = await store.allEntries()
        #expect(entries.count == 7)
    }

    @Test("Pull: viele Zeilen mit identischem Zeitstempel")
    func pullSameTimestamp() async throws {
        let (engine, store, remote) = makeEngine(pageSize: 2, tick: 0)
        for i in 0..<5 {
            await remote.simulateOtherDevice(Folder(ownerID: Fixture.userA, name: "F\(i)", now: Fixture.t0))
        }
        try await engine.pull()
        let entries = await store.allEntries()
        #expect(entries.count == 5)
    }

    @Test("Pull: lokale ungesendete Änderung gewinnt nur, wenn sie neuer ist")
    func pullVersusDirty() {
        var local = Folder(ownerID: Fixture.userA, name: "Lokal", now: Fixture.t0)
        local.version = 1
        local.clientUpdatedAt = Fixture.t(30)
        var server = local
        server.name = "Server"
        server.version = 2

        server.clientUpdatedAt = Fixture.t(10)
        let keep = SyncEngine<Folder>.afterPull(current: LocalEntry(record: local, isDirty: true), server: server)
        #expect(keep?.record.name == "Lokal")
        #expect(keep?.isDirty == true)

        server.clientUpdatedAt = Fixture.t(40)
        let replace = SyncEngine<Folder>.afterPull(current: LocalEntry(record: local, isDirty: true), server: server)
        #expect(replace?.record.name == "Server")
        #expect(replace?.isDirty == false)
    }

    @Test("Pull ersetzt nie eine neuere Version durch eine ältere")
    func pullNeverGoesBack() {
        var local = Folder(ownerID: Fixture.userA, name: "Neu", now: Fixture.t0)
        local.version = 5
        var old = local
        old.name = "Alt"
        old.version = 4
        let result = SyncEngine<Folder>.afterPull(current: LocalEntry(record: local, isDirty: false), server: old)
        #expect(result?.record.name == "Neu")
    }

    @Test("Änderung während des Uploads geht nicht verloren")
    func editDuringPush() {
        var current = Folder(ownerID: Fixture.userA, name: "Noch neuer", now: Fixture.t0)
        current.version = 1
        current.clientUpdatedAt = Fixture.t(30)
        var server = current
        server.name = "Hochgeladen"
        server.version = 2

        let result = SyncEngine<Folder>.afterPush(
            current: LocalEntry(record: current, isDirty: true),
            pushedStamp: Fixture.t(20),
            server: server
        )
        #expect(result.record.name == "Noch neuer")
        #expect(result.record.version == 2)
        #expect(result.isDirty == true)
    }
}
