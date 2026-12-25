import Foundation
import Testing
@testable import InkCore

/// Speicher, der sich wie fehlendes Internet verhält, solange `offline` an ist.
private actor FlakyBlobStore: BlobStore {
    struct NoConnection: Error {}

    var offline = true
    private var blobs: [StoragePath: Data] = [:]

    func goOnline() { offline = false }

    func data(at path: StoragePath) throws -> Data? {
        if offline { throw NoConnection() }
        return blobs[path]
    }

    func put(_ data: Data, at path: StoragePath) throws {
        if offline { throw NoConnection() }
        blobs[path] = data
    }

    func remove(at path: StoragePath) throws {
        if offline { throw NoConnection() }
        blobs[path] = nil
    }
}

@Suite("Handschrift-Backup")
struct PageBackupTests {
    private struct Setup {
        let folder: URL
        let blobs = InMemoryBlobStore()
        let page: Page
        var file: URL { folder.appendingPathComponent("page.esro") }
        var manifest: URL { folder.appendingPathComponent("manifest.json") }

        init(uploaded: Bool = false) {
            folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("ink-backup-tests-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var page = Page(ownerID: Fixture.userA, notebookID: UUID(), now: Fixture.t0)
            if uploaded { page.drawingPath = page.defaultDrawingPath.path }
            self.page = page
        }

        var item: PageBackupItem { PageBackupItem(page: page, fileURL: file) }
        func backup() -> PageBackup { PageBackup(blobs: blobs, manifestURL: manifest) }

        func writeLocal(_ strokes: [Stroke]) throws {
            try InkCodec.encode(strokes).write(to: file, options: .atomic)
        }

        func localStrokes() throws -> [Stroke] {
            try InkCodec.decode(Data(contentsOf: file))
        }

        func remoteStrokes() async throws -> [Stroke] {
            let data = try #require(await blobs.data(at: page.defaultDrawingPath))
            return try InkCodec.decode(data)
        }
    }

    private func stroke() -> Stroke {
        Stroke(pen: .ballpoint, color: .ink, samples: [StrokeSample(5, 5)])
    }

    @Test("Entscheidung: was das Gerät nie gesehen hat, wird nie überschrieben")
    func decisions() {
        #expect(PageBackupAction.decide(localStamp: nil, syncedStamp: nil, hasRemote: false) == .nothing)
        #expect(PageBackupAction.decide(localStamp: nil, syncedStamp: nil, hasRemote: true) == .restore)
        #expect(PageBackupAction.decide(localStamp: nil, syncedStamp: "a", hasRemote: true) == .restore)
        #expect(PageBackupAction.decide(localStamp: "a", syncedStamp: nil, hasRemote: false) == .upload)
        #expect(PageBackupAction.decide(localStamp: "a", syncedStamp: nil, hasRemote: true) == .merge)
        #expect(PageBackupAction.decide(localStamp: "a", syncedStamp: "a", hasRemote: true) == .nothing)
        #expect(PageBackupAction.decide(localStamp: "b", syncedStamp: "a", hasRemote: true) == .upload)
    }

    @Test("Erster Lauf lädt hoch, zweiter tut nichts")
    func firstUpload() async throws {
        let setup = Setup()
        let strokes = [stroke()]
        try setup.writeLocal(strokes)
        let backup = setup.backup()

        let first = await backup.run([setup.item])
        #expect(first.uploaded == [setup.page.id])
        #expect(first.safeCount == 1)
        #expect(try await setup.remoteStrokes().map(\.id) == strokes.map(\.id))

        let second = await backup.run([setup.item])
        #expect(second.uploaded.isEmpty)
        #expect(second.safeCount == 1)
    }

    @Test("Geänderte Seite wird erneut hochgeladen")
    func changedPage() async throws {
        let setup = Setup()
        try setup.writeLocal([stroke()])
        let backup = setup.backup()
        _ = await backup.run([setup.item])

        let newer = [stroke(), stroke()]
        try setup.writeLocal(newer)
        let report = await backup.run([setup.item])
        #expect(report.uploaded == [setup.page.id])
        #expect(try await setup.remoteStrokes().map(\.id) == newer.map(\.id))
    }

    @Test("Seite ohne Striche und ohne Cloud-Stand wird übersprungen")
    func blankPage() async {
        let setup = Setup()
        let report = await setup.backup().run([setup.item])
        #expect(report == PageBackupReport())
    }

    @Test("Neuinstallation: fehlende Datei kommt zurück und wird nicht gleich wieder hochgeladen")
    func restoreAfterReinstall() async throws {
        let setup = Setup(uploaded: true)
        let strokes = [stroke()]
        await setup.blobs.put(InkCodec.encode(strokes), at: setup.page.defaultDrawingPath)
        let backup = setup.backup()

        let first = await backup.run([setup.item])
        #expect(first.changedOnDevice == [setup.page.id])
        #expect(first.uploaded.isEmpty)
        #expect(try setup.localStrokes().map(\.id) == strokes.map(\.id))

        let second = await backup.run([setup.item])
        #expect(second.uploaded.isEmpty)
        #expect(second.changedOnDevice.isEmpty)
    }

    @Test("Auf leerem Gerät gezeichnet, bevor die Sicherung zurück war: nichts geht verloren")
    func mergeKeepsBothSides() async throws {
        let setup = Setup(uploaded: true)
        let old = stroke()
        let new = stroke()
        await setup.blobs.put(InkCodec.encode([old]), at: setup.page.defaultDrawingPath)
        try setup.writeLocal([new])

        let report = await setup.backup().run([setup.item])
        #expect(report.changedOnDevice == [setup.page.id])
        #expect(report.failures.isEmpty)
        #expect(try setup.localStrokes().map(\.id) == [old.id, new.id])
        #expect(try await setup.remoteStrokes().map(\.id) == [old.id, new.id])
    }

    @Test("Kaputte Datei auf dem Gerät ersetzt kein gutes Backup")
    func corruptLocalKeepsRemote() async throws {
        let setup = Setup()
        let good = [stroke()]
        try setup.writeLocal(good)
        let backup = setup.backup()
        _ = await backup.run([setup.item])

        try Data("kaputt".utf8).write(to: setup.file)
        let report = await backup.run([setup.item])
        #expect(report.failures[setup.page.id] != nil)
        #expect(try await setup.remoteStrokes().map(\.id) == good.map(\.id))
    }

    @Test("Kaputte Datei in der Cloud ersetzt keine lokale Seite")
    func corruptRemoteKeepsLocal() async throws {
        let setup = Setup(uploaded: true)
        let local = [stroke()]
        try setup.writeLocal(local)
        await setup.blobs.put(Data("kaputt".utf8), at: setup.page.defaultDrawingPath)

        let report = await setup.backup().run([setup.item])
        #expect(report.failures[setup.page.id] != nil)
        #expect(try setup.localStrokes().map(\.id) == local.map(\.id))
    }

    @Test("Offline: Fehler wird gemeldet, beim nächsten Lauf klappt es")
    func offlineRetries() async throws {
        let setup = Setup()
        try setup.writeLocal([stroke()])
        let flaky = FlakyBlobStore()
        let backup = PageBackup(blobs: flaky, manifestURL: setup.manifest)

        let offline = await backup.run([setup.item])
        #expect(offline.failures[setup.page.id] != nil)
        #expect(offline.safeCount == 0)

        await flaky.goOnline()
        let online = await backup.run([setup.item])
        #expect(online.uploaded == [setup.page.id])
        #expect(online.failures.isEmpty)
    }

    @Test("Überlebt einen App-Neustart: kein doppelter Upload")
    func manifestSurvivesRestart() async throws {
        let setup = Setup()
        try setup.writeLocal([stroke()])
        _ = await setup.backup().run([setup.item])

        let report = await setup.backup().run([setup.item])
        #expect(report.uploaded.isEmpty)
        #expect(report.safeCount == 1)
    }

    @Test("Zusammenführen: jeder Strich nur einmal, die lokale Fassung gewinnt")
    func mergedStrokes() {
        let shared = stroke()
        var localShared = shared
        localShared.color = .red
        let remoteOnly = stroke()
        let localOnly = stroke()

        let result = PageBackup.merged(remote: [shared, remoteOnly], local: [localShared, localOnly])
        #expect(result.map(\.id) == [shared.id, remoteOnly.id, localOnly.id])
        #expect(result[0].color == .red)
    }
}
