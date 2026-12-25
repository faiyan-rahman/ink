import Foundation
import Testing
@testable import InkCore

@Suite("Bilder und eigene Sticker")
struct ImageAssetStoreTests {
    private let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])
    private let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3])

    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ink-image-tests-\(UUID().uuidString)")
    }

    @Test("Bild wird einmal hochgeladen, unter der richtigen Endung")
    func uploadOnce() async throws {
        let blobs = InMemoryBlobStore()
        let store = ImageAssetStore(blobs: blobs, ownerID: Fixture.userA, directory: folder())
        let id = try await store.add(jpeg)

        let first = await store.uploadPending()
        #expect(first.uploaded == 1)
        #expect(first.failures.isEmpty)
        let path = StoragePath.image(ownerID: Fixture.userA, imageID: id, fileExtension: "jpg")
        #expect(await blobs.data(at: path) == jpeg)

        let second = await store.uploadPending()
        #expect(second.uploaded == 0)
    }

    @Test("Neuinstallation: fehlendes Bild kommt aus der Cloud zurück")
    func restore() async throws {
        let blobs = InMemoryBlobStore()
        let first = ImageAssetStore(blobs: blobs, ownerID: Fixture.userA, directory: folder())
        let id = try await first.add(png)
        _ = await first.uploadPending()

        let fresh = ImageAssetStore(blobs: blobs, ownerID: Fixture.userA, directory: folder())
        #expect(fresh.localURL(for: id) == nil)
        #expect(try await fresh.fetch(id))
        let url = try #require(fresh.localURL(for: id))
        #expect(try Data(contentsOf: url) == png)
        #expect(await fresh.uploadPending().uploaded == 0)
    }

    @Test("Unbekanntes Bild: nichts da, kein Fehler")
    func unknownImage() async throws {
        let store = ImageAssetStore(blobs: InMemoryBlobStore(), ownerID: Fixture.userA, directory: folder())
        #expect(try await store.fetch(UUID()) == false)
    }

    @Test("Andere Dateiformate werden abgelehnt")
    func rejectsUnknownFormat() async {
        let store = ImageAssetStore(blobs: InMemoryBlobStore(), ownerID: Fixture.userA, directory: folder())
        await #expect(throws: ImageAssetStore.StoreError.unsupportedFormat) {
            _ = try await store.add(Data("kein Bild".utf8))
        }
    }

    @Test("Abgleich: Sticker beider Geräte bleiben, Gelöschtes kommt nicht zurück")
    func libraryMerge() {
        let a = StickerLibrary.Item(id: UUID(), aspect: 1)
        let b = StickerLibrary.Item(id: UUID(), aspect: 2)
        var here = StickerLibrary(items: [a])
        var there = StickerLibrary(items: [a, b])
        #expect(StickerLibrary.merged(here, there).items == [a, b])
        here.remove(a.id)
        there.add(a)
        #expect(StickerLibrary.merged(there, here).items == [b])
    }

    @Test("Sticker-Liste kommt nach einer Neuinstallation zurück")
    func librarySync() async throws {
        let blobs = InMemoryBlobStore()
        let item = StickerLibrary.Item(id: UUID(), aspect: 1.5)
        let first = ImageAssetStore(blobs: blobs, ownerID: Fixture.userA, directory: folder())
        try await first.addSticker(item)
        try await first.syncLibrary()

        let fresh = ImageAssetStore(blobs: blobs, ownerID: Fixture.userA, directory: folder())
        try await fresh.syncLibrary()
        #expect(await fresh.stickers == [item])
    }

    @Test("Ältere Seiten ohne Bild-Felder bleiben lesbar")
    func oldElementJSON() throws {
        let json = """
        {"id":"\(UUID().uuidString)","kind":"text","text":"Hallo","x":1,"y":2,"width":240,"rotation":0,
         "font":"sf","size":18,"weight":1,"color":{"rgba":286531839}}
        """
        let element = try JSONDecoder().decode(PageElement.self, from: Data(json.utf8))
        #expect(element.text == "Hallo")
        #expect(element.imageID == nil)
    }

    @Test("Bild und Haftnotiz überleben Speichern und Laden")
    func imageAndNoteRoundTrip() throws {
        let content = PageContent(elements: [
            PageElement(kind: .image, width: 200, imageID: UUID(), aspect: 0.75),
            PageElement(kind: .note, text: "Merken"),
        ])
        #expect(try InkCodec.decodeContent(InkCodec.encode(content)).elements == content.elements)
        #expect(content.elements[1].isText)
        #expect(!content.elements[0].isText)
    }
}
