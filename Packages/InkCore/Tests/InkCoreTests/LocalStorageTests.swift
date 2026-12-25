import Foundation
import Testing
@testable import InkCore

@Suite("Datei-Speicher")
struct FileSyncStoreTests {

    /// Eigener Ordner pro Test, damit sich Tests nicht stören.
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("ink-tests-\(UUID().uuidString)")
            .appendingPathComponent("folders.json")
    }

    @Test("Überlebt einen Neustart (neue Instanz, gleiche Datei)")
    func survivesRestart() async throws {
        let url = tempURL()
        let folder = Folder(ownerID: Fixture.userA, name: "Uni", now: Fixture.t0)

        let first = FileSyncStore<Folder>(fileURL: url)
        try await first.saveLocal(folder)
        try await first.setCursor(Fixture.t(5))

        let reopened = FileSyncStore<Folder>(fileURL: url)
        let entry = await reopened.entry(id: folder.id)
        #expect(entry?.record == folder)
        #expect(entry?.isDirty == true)
        let cursor = await reopened.cursor()
        #expect(cursor == Fixture.t(5))
    }

    @Test("Kaputte Datei → leerer Speicher statt Absturz")
    func corruptFile() async throws {
        let url = tempURL()
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("kein json".utf8).write(to: url)

        let store = FileSyncStore<Folder>(fileURL: url)
        let all = await store.allEntries()
        #expect(all.isEmpty)
    }

    @Test("Sync-Engine arbeitet mit dem Datei-Speicher")
    func worksWithEngine() async throws {
        let url = tempURL()
        let store = FileSyncStore<Folder>(fileURL: url)
        let remote = InMemoryRemoteTable<Folder>(startingAt: Fixture.t(1000))
        let engine = SyncEngine<Folder>(store: store, remote: remote)
        let folder = Folder(ownerID: Fixture.userA, name: "Uni", now: Fixture.t0)
        try await store.saveLocal(folder)

        let report = try await engine.sync()
        #expect(report.pushed == 1)

        let reopened = FileSyncStore<Folder>(fileURL: url)
        let entry = await reopened.entry(id: folder.id)
        #expect(entry?.isDirty == false)
        #expect(entry?.record.version == 1)
    }

    @Test("removeAll leert Einträge und Cursor")
    func removeAll() async throws {
        let url = tempURL()
        let store = FileSyncStore<Folder>(fileURL: url)
        try await store.saveLocal(Folder(ownerID: Fixture.userA, name: "Uni", now: Fixture.t0))
        try await store.setCursor(Fixture.t(5))
        try await store.removeAll()

        let reopened = FileSyncStore<Folder>(fileURL: url)
        let all = await reopened.allEntries()
        #expect(all.isEmpty)
        let cursor = await reopened.cursor()
        #expect(cursor == nil)
    }

    @Test("observe meldet Anfangsstand und Änderungen")
    func observe() async throws {
        let store = FileSyncStore<Folder>(fileURL: tempURL())
        var iterator = store.observe().makeAsyncIterator()

        let first = await iterator.next()
        #expect(first?.isEmpty == true)

        try await store.saveLocal(Folder(ownerID: Fixture.userA, name: "Neu", now: Fixture.t0))
        let second = await iterator.next()
        #expect(second?.count == 1)
    }
}

/// Zählt, wie oft der Sync lief.
actor CallCounter {
    var value = 0
    func increment() { value += 1 }
}

@Suite("Sync-Zeitplan")
struct SyncSchedulerTests {

    @Test("Mehrere Änderungen kurz hintereinander → ein Sync")
    func debounce() async throws {
        let counter = CallCounter()
        let scheduler = SyncScheduler(delay: .milliseconds(50)) { await counter.increment() }
        await scheduler.request()
        await scheduler.request()
        await scheduler.request()
        try await Task.sleep(for: .milliseconds(500))
        let value = await counter.value
        #expect(value == 1)
    }

    @Test("syncNow läuft sofort")
    func syncNow() async {
        let counter = CallCounter()
        let scheduler = SyncScheduler(delay: .seconds(60)) { await counter.increment() }
        await scheduler.syncNow()
        let value = await counter.value
        #expect(value == 1)
    }
}
