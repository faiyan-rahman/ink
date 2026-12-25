import Foundation
import Testing
@testable import InkCore

@Suite("Text und Sticker")
struct PageElementTests {
    private func stroke() -> Stroke {
        Stroke(pen: .ballpoint, color: .ink, samples: [StrokeSample(5, 5)])
    }

    @Test("Text und Sticker überleben Speichern und Laden, samt Strichen")
    func roundTrip() throws {
        let content = PageContent(
            strokes: [stroke()],
            elements: [
                PageElement(text: "Klausur: Öl & ✅", x: 10, y: 20, width: 300, rotation: 0.5, font: "Georgia",
                            size: 24, weight: 4, color: .red, background: .highlightYellow),
                PageElement(kind: .sticker, text: "🪐", x: 100, y: 200, size: 64),
            ])
        let decoded = try InkCodec.decodeContent(InkCodec.encode(content))
        #expect(decoded.elements == content.elements)
        #expect(decoded.strokes.map(\.id) == content.strokes.map(\.id))
    }

    @Test("Seiten ohne Text bleiben im alten Format, und alte Dateien sind lesbar")
    func oldFormatStaysReadable() throws {
        let strokes = [stroke()]
        let old = InkCodec.encode(strokes)
        let saved = try InkCodec.encode(PageContent(strokes: strokes))
        #expect(saved == old)
        let decoded = try InkCodec.decodeContent(old)
        #expect(decoded.elements.isEmpty)
        #expect(decoded.strokes.map(\.id) == strokes.map(\.id))
    }

    @Test("Nur-Striche-Lesen versteht auch Seiten mit Text")
    func strokesFromNewFormat() throws {
        let content = PageContent(strokes: [stroke()], elements: [PageElement(text: "Hallo")])
        let strokes = try InkCodec.decode(InkCodec.encode(content))
        #expect(strokes.map(\.id) == content.strokes.map(\.id))
    }

    @Test("Abgeschnittene Textdaten werden erkannt")
    func truncatedElements() throws {
        let data = try InkCodec.encode(PageContent(elements: [PageElement(text: "Hallo")]))
        #expect(throws: InkCodec.DecodingError.truncated) {
            _ = try InkCodec.decodeContent(data.dropLast(3))
        }
    }

    @Test("Datei aus einer neueren App-Version wird abgelehnt, nicht falsch gelesen")
    func futureVersion() throws {
        var bytes = [UInt8](InkCodec.encode([stroke()]))
        bytes[4] = 99
        #expect(throws: InkCodec.DecodingError.unsupportedVersion(99)) {
            _ = try InkCodec.decodeContent(Data(bytes))
        }
    }

    @Test("Rückgängig und Wiederholen gelten auch für Text")
    func undoRedo() {
        var document = InkDocument()
        document.checkpoint()
        document.mutateElements { $0.append(PageElement(text: "Hallo")) }
        #expect(document.elements.count == 1)
        document.undo()
        #expect(document.elements.isEmpty)
        document.redo()
        #expect(document.elements.count == 1)
    }

    @Test("Leer verworfene Textblase hinterlässt keinen Rückgängig-Schritt")
    func discardCheckpoint() {
        var document = InkDocument()
        document.checkpoint()
        document.discardLastCheckpoint()
        #expect(!document.canUndo)
    }

    @Test("Striche rückgängig machen lässt Text unberührt")
    func strokeUndoKeepsElements() {
        var document = InkDocument(strokes: [], elements: [PageElement(text: "Bleibt")])
        document.add(stroke())
        document.undo()
        #expect(document.strokes.isEmpty)
        #expect(document.elements.count == 1)
    }

    @Test("Zusammenführen: jedes Element nur einmal, die lokale Fassung gewinnt")
    func merge() {
        let shared = PageElement(text: "alt")
        var changed = shared
        changed.text = "neu"
        let remoteOnly = PageElement(text: "Cloud")
        let localOnly = PageElement(text: "Gerät")
        let result = PageContent.merged(
            remote: PageContent(elements: [shared, remoteOnly]),
            local: PageContent(elements: [changed, localOnly]))
        #expect(result.elements.map(\.text) == ["neu", "Cloud", "Gerät"])
    }

    @Test("Backup sichert Text mit und führt ihn beim Zusammenführen zusammen")
    func backupKeepsElements() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ink-element-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("page.esro")
        var page = Page(ownerID: Fixture.userA, notebookID: UUID(), now: Fixture.t0)
        page.drawingPath = page.defaultDrawingPath.path
        let blobs = InMemoryBlobStore()
        await blobs.put(
            try InkCodec.encode(PageContent(elements: [PageElement(text: "Cloud")])),
            at: page.defaultDrawingPath)
        try InkCodec.encode(PageContent(elements: [PageElement(text: "Gerät")])).write(to: file)

        let backup = PageBackup(blobs: blobs, manifestURL: folder.appendingPathComponent("manifest.json"))
        let report = await backup.run([PageBackupItem(page: page, fileURL: file)])
        #expect(report.failures.isEmpty)

        let local = try InkCodec.decodeContent(Data(contentsOf: file))
        #expect(local.elements.map(\.text) == ["Cloud", "Gerät"])
        let remote = try #require(await blobs.data(at: page.defaultDrawingPath))
        #expect(try InkCodec.decodeContent(remote).elements.map(\.text) == ["Cloud", "Gerät"])
    }
}
