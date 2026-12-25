import Foundation
import Testing
@testable import InkCore

@Suite("Eigene Planeten und Cover")
struct PlanetSpecTests {
    @Test("Eigener Planet überlebt Speichern und Laden")
    func roundTrip() {
        let spec = PlanetSpec(surface: "gas", color: 0x3F6FB6, ring: true)
        #expect(PlanetSpec(encoded: spec.encoded) == spec)
        #expect(PlanetSpec(encoded: PlanetSpec(surface: "ice", ring: false).encoded)?.ring == false)
    }

    @Test("Vorhandene Planeten bleiben, was sie waren")
    func oldValues() {
        let spec = PlanetSpec(encoded: "planet:ocean")
        #expect(spec == PlanetSpec(surface: "ocean"))
        #expect(spec?.encoded == "planet:ocean")
    }

    @Test("Fremde Werte werden nicht als Planet gelesen")
    func garbage() {
        #expect(PlanetSpec(encoded: nil) == nil)
        #expect(PlanetSpec(encoded: "folder") == nil)
        #expect(PlanetSpec(encoded: "planet:") == nil)
        #expect(PlanetSpec(encoded: "planet:gas|color=xyz")?.color == nil)
    }

    @Test("Ordner von vor dem Update bleiben lesbar und sind kein Favorit")
    func oldFolder() throws {
        let data = try JSONEncoder().encode(Folder(ownerID: Fixture.userA, name: "Uni", now: Fixture.t0))
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["favorite"] = nil
        let decoded = try JSONDecoder().decode(Folder.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.name == "Uni")
        #expect(decoded.isFavorite == false)
    }

    @Test("Favorit geht unter dem Spaltennamen zum Server")
    func favoriteColumn() throws {
        var folder = Folder(ownerID: Fixture.userA, name: "Uni", now: Fixture.t0)
        folder.isFavorite = true
        #expect(try Fixture.jsonObject(folder)["favorite"] as? Bool == true)
    }

    @Test("Foto als Cover wird erkannt, normale Cover nicht")
    func coverPhoto() {
        let id = UUID()
        var notebook = Notebook(ownerID: Fixture.userA, title: "Mathe", coverStyle: Notebook.coverValue(photoID: id))
        #expect(notebook.coverPhotoID == id)
        notebook.coverStyle = "sky"
        #expect(notebook.coverPhotoID == nil)
    }
}
