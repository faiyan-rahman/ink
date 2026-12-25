import Foundation
import Testing
@testable import InkCore

@Suite("Modelle ↔ JSON (Spaltennamen wie in Postgres)")
struct ModelCodingTests {

    @Test("Folder benutzt snake_case-Spalten")
    func folderKeys() throws {
        let folder = Folder(ownerID: Fixture.userA, name: "Uni", now: Fixture.t0)
        let json = try Fixture.jsonObject(folder)
        #expect(Set(json.keys) == [
            "id", "owner_id", "parent_id", "name", "sort_index", "color", "icon", "favorite",
            "created_at", "updated_at", "client_updated_at", "version", "deleted_at",
        ])
    }

    @Test("nil wird als JSON-null geschrieben, nicht weggelassen")
    func nilIsEncodedAsNull() throws {
        var folder = Folder(ownerID: Fixture.userA, parentID: UUID(), name: "Unterordner", now: Fixture.t0)
        folder.parentID = nil // auf oberste Ebene verschoben
        let json = try Fixture.jsonObject(folder)
        #expect(json["parent_id"] is NSNull)
        #expect(json["deleted_at"] is NSNull)
    }

    @Test("Roundtrip für alle Modelle", arguments: 0..<7)
    func roundTrip(_ which: Int) throws {
        let a = Fixture.userA
        let t = Fixture.t0
        switch which {
        case 0: try assertRoundTrip(Folder(ownerID: a, name: "F", now: t))
        case 1: try assertRoundTrip(Notebook(ownerID: a, title: "N", now: t))
        case 2: try assertRoundTrip(Page(ownerID: a, notebookID: UUID(), pdf: (documentID: UUID(), pageIndex: 3), now: t))
        case 3: try assertRoundTrip(PDFDocumentRecord(ownerID: a, fileName: "Skript.pdf", pageCount: 12, byteSize: 1024, now: t))
        case 4: try assertRoundTrip(FontAsset(ownerID: a, familyName: "Inter", displayName: "Inter", postScriptName: "Inter-Regular", format: .ttf, now: t))
        case 5: try assertRoundTrip(Note(ownerID: a, title: "Einkauf",
                                         blocks: [Block(.heading(level: 1), text: "Liste"),
                                                  Block(.todo(checked: true), text: "Milch")],
                                         now: t))
        default: try assertRoundTrip(CalendarEvent(ownerID: a, title: "Vorlesung",
                                                    startsAt: t, endsAt: t.addingTimeInterval(5400),
                                                    timeZone: "Europe/Berlin",
                                                    recurrenceRule: "FREQ=WEEKLY;BYDAY=MO", now: t))
        }
    }

    private func assertRoundTrip<R: SyncableRecord>(_ record: R) throws {
        let data = try Fixture.encoder.encode(record)
        let decoded = try Fixture.decoder.decode(R.self, from: data)
        #expect(decoded == record)
    }

    @Test("Profile-Einstellungen sind beliebiges JSON")
    func profileSettings() throws {
        var profile = Profile(userID: Fixture.userA, displayName: "F", now: Fixture.t0)
        profile.settings = ["defaultPaper": .string("dotted"), "penWidth": .number(2.5), "darkCanvas": .bool(true)]
        let decoded = try Fixture.decoder.decode(Profile.self, from: Fixture.encoder.encode(profile))
        #expect(decoded.settings["penWidth"] == .number(2.5))
        #expect(decoded == profile)
    }

    @Test("Ein Termin endet nie vor seinem Beginn (wie der DB-Constraint)")
    func eventEndClamped() {
        let e = CalendarEvent(ownerID: Fixture.userA, title: "x",
                              startsAt: Fixture.t(100), endsAt: Fixture.t(0))
        #expect(e.endsAt == e.startsAt)
    }
}

@Suite("Block-JSON")
struct BlockCodingTests {

    @Test("Blöcke sind flaches JSON mit 'type'")
    func flatJSON() throws {
        let block = Block(.todo(checked: true), text: "Milch", indent: 1)
        let json = try Fixture.jsonObject(block)
        #expect(json["type"] as? String == "todo")
        #expect(json["checked"] as? Bool == true)
        #expect(json["indent"] as? Double == 1 || json["indent"] as? Int == 1)
        #expect(json["id"] as? String == block.id.uuidString.lowercased())
    }

    @Test("Alle bekannten Typen überleben den Roundtrip")
    func roundTrip() throws {
        let blocks: [Block] = [
            Block(.paragraph, text: "Hallo **Welt**"),
            Block(.heading(level: 2), text: "Titel"),
            Block(.bulletedListItem, text: "a", indent: 2),
            Block(.numberedListItem, text: "b"),
            Block(.todo(checked: false), text: "c"),
            Block(.quote, text: "Zitat\nzweite Zeile"),
            Block(.code(language: "swift"), text: "let x = 1"),
            Block(.divider),
            Block(.image(storagePath: "aaaa/bild.png"), text: "Alt-Text"),
        ]
        let decoded = try Fixture.decoder.decode([Block].self, from: Fixture.encoder.encode(blocks))
        #expect(decoded == blocks)
    }

    @Test("Unbekannter Block-Typ bleibt beim Zurückschreiben erhalten")
    func unknownTypeIsPreserved() throws {
        let json = #"{"id":"11111111-2222-4333-8444-555555555555","type":"table","rows":[["a","b"]],"text":""}"#
        let block = try Fixture.decoder.decode(Block.self, from: Data(json.utf8))
        guard case .unknown(let type, _) = block.kind else {
            Issue.record("Erwartet .unknown, bekam \(block.kind)")
            return
        }
        #expect(type == "table")

        let reencoded = try Fixture.jsonObject(block)
        #expect(reencoded["type"] as? String == "table")
        #expect((reencoded["rows"] as? [[String]]) == [["a", "b"]])
    }

    @Test("Block ohne id ist ein Fehler")
    func missingIDThrows() {
        #expect(throws: DecodingError.self) {
            try Fixture.decoder.decode(Block.self, from: Data(#"{"type":"paragraph"}"#.utf8))
        }
    }
}
