import Foundation
import Testing
@testable import InkCore

@Suite("Live-Übertragung")
struct LiveTests {
    private func stroke(_ x: Double = 5) -> Stroke {
        Stroke(pen: .ballpoint, color: .ink, samples: [StrokeSample(x, 5)])
    }

    @Test("Änderung findet neue, geänderte und entfernte Striche und Elemente")
    func diffFindsEverything() {
        let kept = stroke(), gone = stroke(), added = stroke()
        var moved = stroke()
        let old = PageContent(strokes: [kept, gone, moved], elements: [PageElement(text: "bleibt")])
        moved.color = .red
        let note = PageElement(kind: .note, text: "neu")
        let new = PageContent(strokes: [kept, moved, added], elements: [note])

        let delta = PageDelta.diff(from: old, to: new)
        #expect(Set(delta.upsertedStrokes.map(\.id)) == [moved.id, added.id])
        #expect(delta.removedStrokes == [gone.id])
        #expect(delta.upsertedElements == [note])
        #expect(delta.removedElements == old.elements.map(\.id))
    }

    @Test("Angewendet ergibt die Änderung denselben Stand wie beim Absender")
    func applyMatchesSender() {
        let a = stroke(), b = stroke()
        var changed = a
        changed.color = .red
        let old = PageContent(strokes: [a, b], elements: [PageElement(text: "x")])
        let new = PageContent(strokes: [changed, stroke()], elements: [PageElement(text: "y")])
        let result = PageDelta.diff(from: old, to: new).applied(to: old)
        #expect(result.strokes.map(\.id) == new.strokes.map(\.id))
        #expect(result.strokes[0].color == .red)
        #expect(result.elements == new.elements)
    }

    @Test("Keine Änderung: nichts zu senden")
    func noChange() {
        let content = PageContent(strokes: [stroke()])
        #expect(PageDelta.diff(from: content, to: content).isEmpty)
    }

    @Test("Zweimal dieselbe Nachricht verdoppelt nichts")
    func applyTwice() {
        let new = PageContent(strokes: [stroke()])
        let delta = PageDelta.diff(from: PageContent(), to: new)
        let once = delta.applied(to: PageContent())
        #expect(delta.applied(to: once).strokes.count == 1)
    }

    @Test("Nachrichten überleben den Weg durchs Netz")
    func messagesRoundTrip() throws {
        var delta = PageDelta()
        delta.upsertedStrokes = [stroke()]
        delta.upsertedElements = [PageElement(text: "Hallo")]
        delta.removedStrokes = [UUID()]
        let device = UUID(), page = UUID()
        let position = LivePosition(deviceName: "iPad", notebookID: UUID(), pageID: page, isWriting: true)
        for body: LiveMessage.Body in [
            .hello(position), .position(position), .pageDelta(pageID: page, delta: delta),
            .liveStroke(pageID: page, data: Data([1, 2])), .changed, .goodbye,
        ] {
            let message = LiveMessage(deviceID: device, body: body)
            let decoded = try JSONDecoder().decode(LiveMessage.self, from: JSONEncoder().encode(message))
            if case .pageDelta(_, let received) = decoded.body {
                #expect(received.upsertedStrokes.map(\.id) == delta.upsertedStrokes.map(\.id))
                #expect(received.upsertedElements == delta.upsertedElements)
                #expect(received.removedStrokes == delta.removedStrokes)
            } else {
                #expect(decoded == message)
            }
        }
    }

    @Test("Geräte ohne Lebenszeichen verschwinden, aktive bleiben")
    func peersExpire() {
        var peers = LivePeers()
        let quiet = UUID(), active = UUID()
        peers.update(quiet, position: LivePosition(deviceName: "iPad"), at: Fixture.t0)
        peers.update(active, position: LivePosition(deviceName: "iPhone"), at: Fixture.t0)
        peers.update(active, position: LivePosition(deviceName: "iPhone", isWriting: true), at: Fixture.t(20))
        peers.removeExpired(at: Fixture.t(30))
        #expect(peers.peers.map(\.id) == [active])
        #expect(peers.peers[0].position.isWriting)
        peers.remove(active)
        #expect(peers.peers.isEmpty)
    }

    // MARK: Zwei Geräte, eine Seite

    @Test("Entscheidung mit zwei Geräten: nur Neues ersetzen, beides Neue zusammenführen")
    func decisionsWithRevisions() {
        func decide(local: String, remote: String?) -> PageBackupAction {
            PageBackupAction.decide(
                localStamp: local, syncedStamp: "a", hasRemote: true,
                remoteRevision: remote, syncedRevision: "r1")
        }
        #expect(decide(local: "a", remote: "r1") == .nothing)
        #expect(decide(local: "b", remote: "r1") == .upload)
        #expect(decide(local: "a", remote: "r2") == .restore)
        #expect(decide(local: "b", remote: "r2") == .merge)
        #expect(decide(local: "a", remote: nil) == .nothing) // Seite von vor dem Update
    }

    private struct Device {
        let blobs: InMemoryBlobStore
        let file: URL
        let backup: PageBackup

        init(blobs: InMemoryBlobStore) {
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("ink-live-tests-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            self.blobs = blobs
            file = folder.appendingPathComponent("page.esro")
            backup = PageBackup(blobs: blobs, manifestURL: folder.appendingPathComponent("manifest.json"))
        }

        func write(_ strokes: [Stroke]) throws {
            try InkCodec.encode(strokes).write(to: file, options: .atomic)
        }

        func strokes() throws -> [Stroke] {
            try InkCodec.decode(Data(contentsOf: file))
        }

        /// Ein Abgleich; `page` bekommt die neue Revision wie vom Server.
        func sync(_ page: inout Page) async throws {
            let report = await backup.run([PageBackupItem(page: page, fileURL: file)])
            #expect(report.failures.isEmpty)
            if let revision = report.revisions[page.id] {
                page.drawingPath = page.defaultDrawingPath.path
                page.drawingRevision = revision
            }
        }
    }

    @Test("Gerät B bekommt die neue Seite von Gerät A")
    func secondDeviceGetsUpdate() async throws {
        let blobs = InMemoryBlobStore()
        let a = Device(blobs: blobs), b = Device(blobs: blobs)
        var page = Page(ownerID: Fixture.userA, notebookID: UUID(), now: Fixture.t0)
        let first = stroke()
        try a.write([first])
        try await a.sync(&page)
        try await b.sync(&page)
        #expect(try b.strokes().map(\.id) == [first.id])

        let second = stroke()
        try a.write([first, second])
        try await a.sync(&page)
        try await b.sync(&page)
        #expect(try b.strokes().map(\.id) == [first.id, second.id])
    }

    @Test("Auf A Radiertes verschwindet auch auf B, wenn B nichts geändert hat")
    func erasingTravels() async throws {
        let blobs = InMemoryBlobStore()
        let a = Device(blobs: blobs), b = Device(blobs: blobs)
        var page = Page(ownerID: Fixture.userA, notebookID: UUID(), now: Fixture.t0)
        let keep = stroke(), erase = stroke()
        try a.write([keep, erase])
        try await a.sync(&page)
        try await b.sync(&page)

        try a.write([keep])
        try await a.sync(&page)
        try await b.sync(&page)
        #expect(try b.strokes().map(\.id) == [keep.id])
    }

    @Test("Beide schreiben auf derselben Seite: nichts geht verloren, beide enden gleich")
    func bothWrite() async throws {
        let blobs = InMemoryBlobStore()
        let a = Device(blobs: blobs), b = Device(blobs: blobs)
        var page = Page(ownerID: Fixture.userA, notebookID: UUID(), now: Fixture.t0)
        let base = stroke()
        try a.write([base])
        try await a.sync(&page)
        try await b.sync(&page)

        let fromA = stroke(), fromB = stroke()
        try a.write([base, fromA])
        try b.write([base, fromB])
        try await a.sync(&page) // A lädt zuerst hoch
        try await b.sync(&page) // B sieht das, führt zusammen, lädt hoch
        try await a.sync(&page) // A übernimmt

        let expected: Set<UUID> = [base.id, fromA.id, fromB.id]
        #expect(Set(try a.strokes().map(\.id)) == expected)
        #expect(Set(try b.strokes().map(\.id)) == expected)
    }

    @Test("Alte Liste vom letzten App-Stand wird weiterverwendet: kein doppelter Upload")
    func oldManifest() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ink-old-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("page.esro")
        let manifest = folder.appendingPathComponent("manifest.json")
        let blobs = InMemoryBlobStore()
        var page = Page(ownerID: Fixture.userA, notebookID: UUID(), now: Fixture.t0)
        try InkCodec.encode([stroke()]).write(to: file)

        // Stempel wie vom echten Lauf holen, dann im alten Format ablegen.
        let current = PageBackup(blobs: blobs, manifestURL: manifest)
        let report = await current.run([PageBackupItem(page: page, fileURL: file)])
        page.drawingPath = page.defaultDrawingPath.path
        #expect(report.uploaded == [page.id])
        let stamp = try #require(await current.syncedStamp(for: page.id))
        try JSONEncoder().encode([page.id: stamp]).write(to: manifest)

        let restarted = PageBackup(blobs: blobs, manifestURL: manifest)
        let again = await restarted.run([PageBackupItem(page: page, fileURL: file)])
        #expect(again.uploaded.isEmpty)
        #expect(again.changedOnDevice.isEmpty)
    }
}
