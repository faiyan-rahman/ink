import Foundation
import Testing
@testable import InkCore

@Suite("Markdown ↔ Blöcke")
struct MarkdownCodecTests {

    @Test("Export in Markdown")
    func export() {
        let blocks: [Block] = [
            Block(.heading(level: 1), text: "Einkauf"),
            Block(.todo(checked: false), text: "Milch"),
            Block(.todo(checked: true), text: "Brot"),
            Block(.paragraph, text: "Und noch:"),
            Block(.numberedListItem, text: "eins"),
            Block(.numberedListItem, text: "zwei"),
            Block(.numberedListItem, text: "unterpunkt", indent: 1),
            Block(.numberedListItem, text: "drei"),
            Block(.divider),
            Block(.code(language: "swift"), text: "print(1)"),
        ]
        #expect(MarkdownCodec.markdown(from: blocks) == """
        # Einkauf

        - [ ] Milch
        - [x] Brot

        Und noch:

        1. eins
        2. zwei
          1. unterpunkt
        3. drei

        ---

        ```swift
        print(1)
        ```
        """)
    }

    @Test("Import aus Markdown")
    func importMarkdown() {
        let md = """
        ## Woche 46
        Erster Absatz
        geht weiter.

        - Punkt
          - eingerückt
        * [x] erledigt
        3. Nummer

        > Zitat
        > zweite Zeile

        ```
        code
          eingerückt
        ```
        ![Tafelbild](aaaa/tafel.png)
        ***
        """
        let blocks = MarkdownCodec.blocks(fromMarkdown: md)
        #expect(blocks.map(\.kind) == [
            .heading(level: 2), .paragraph,
            .bulletedListItem, .bulletedListItem, .todo(checked: true), .numberedListItem,
            .quote, .code(language: nil), .image(storagePath: "aaaa/tafel.png"), .divider,
        ])
        #expect(blocks[1].text == "Erster Absatz\ngeht weiter.")
        #expect(blocks[3].indent == 1)
        #expect(blocks[4].text == "erledigt")
        #expect(blocks[6].text == "Zitat\nzweite Zeile")
        #expect(blocks[7].text == "code\n  eingerückt")
        #expect(blocks[8].text == "Tafelbild")
    }

    @Test("Export → Import ergibt dieselben Typen und Texte")
    func roundTrip() {
        let original: [Block] = [
            Block(.heading(level: 3), text: "H3"),
            Block(.paragraph, text: "Text mit **fett**"),
            Block(.bulletedListItem, text: "a"),
            Block(.bulletedListItem, text: "b", indent: 1),
            Block(.quote, text: "q"),
            Block(.code(language: "sql"), text: "select 1;"),
        ]
        let back = MarkdownCodec.blocks(fromMarkdown: MarkdownCodec.markdown(from: original))
        #expect(back.map(\.kind) == original.map(\.kind))
        #expect(back.map(\.text) == original.map(\.text))
        #expect(back.map(\.indent) == original.map(\.indent))
    }
}

@Suite("Editier-Regeln (Notion-artig)")
struct BlockEditingTests {

    @Test("Enter in der Mitte teilt den Absatz")
    func splitParagraph() throws {
        let p = Block(.paragraph, text: "HalloWelt")
        var doc = BlockDocument(blocks: [p])
        let result = doc.splitBlock(id: p.id, at: 5) // mutating → nicht im Makro
        let focus = try #require(result)
        #expect(doc.blocks.map(\.text) == ["Hallo", "Welt"])
        #expect(focus.blockID == doc.blocks[1].id && focus.offset == 0)
    }

    @Test("Enter in einer Liste setzt die Liste fort, Todo startet unerledigt")
    func continueList() {
        let todo = Block(.todo(checked: true), text: "Milch", indent: 1)
        var doc = BlockDocument(blocks: [todo])
        doc.splitBlock(id: todo.id, at: 5)
        #expect(doc.blocks[1].kind == .todo(checked: false))
        #expect(doc.blocks[1].indent == 1)
    }

    @Test("Enter nach Überschrift gibt einen Absatz")
    func headingThenParagraph() {
        let h = Block(.heading(level: 1), text: "Titel")
        var doc = BlockDocument(blocks: [h])
        doc.splitBlock(id: h.id, at: 5)
        #expect(doc.blocks[1].kind == .paragraph)
    }

    @Test("Enter im leeren Listenpunkt: erst ausrücken, dann Liste verlassen")
    func emptyListItemExits() {
        let item = Block(.bulletedListItem, text: "", indent: 1)
        var doc = BlockDocument(blocks: [item])
        doc.splitBlock(id: item.id, at: 0)
        #expect(doc.blocks.count == 1 && doc.blocks[0].indent == 0)
        doc.splitBlock(id: item.id, at: 0)
        #expect(doc.blocks[0].kind == .paragraph)
    }

    @Test("Enter im Code-Block ist ein Zeilenumbruch")
    func enterInCode() {
        let code = Block(.code(language: nil), text: "ab")
        var doc = BlockDocument(blocks: [code])
        let focus = doc.splitBlock(id: code.id, at: 1)
        #expect(doc.blocks.count == 1 && doc.blocks[0].text == "a\nb")
        #expect(focus?.offset == 2)
    }

    @Test("Backspace: Formatierung weg, dann verschmelzen")
    func backspace() throws {
        let a = Block(.paragraph, text: "Hallo ")
        let b = Block(.heading(level: 2), text: "Welt")
        var doc = BlockDocument(blocks: [a, b])

        doc.backspaceAtStart(of: b.id)
        #expect(doc.blocks[1].kind == .paragraph)

        let result = doc.backspaceAtStart(of: b.id)
        let focus = try #require(result)
        #expect(doc.blocks.map(\.text) == ["Hallo Welt"])
        #expect(focus == BlockFocus(blockID: a.id, offset: 6))
    }

    @Test("Backspace nach einem Trenner entfernt den Trenner")
    func backspaceAfterDivider() {
        let d = Block(.divider)
        let p = Block(.paragraph, text: "x")
        var doc = BlockDocument(blocks: [Block(.paragraph, text: "oben"), d, p])
        doc.backspaceAtStart(of: p.id)
        #expect(doc.blocks.map(\.kind) == [.paragraph, .paragraph])
    }

    @Test("Markdown-Kürzel wandeln Absätze um",
          arguments: [
            ("# ", Block.Kind.heading(level: 1)),
            ("## ", .heading(level: 2)),
            ("- ", .bulletedListItem),
            ("1. ", .numberedListItem),
            ("[] ", .todo(checked: false)),
            ("> ", .quote),
            ("```swift ", .code(language: "swift")),
          ])
    func shortcuts(_ typed: String, _ expected: Block.Kind) {
        let p = Block(.paragraph, text: typed)
        var doc = BlockDocument(blocks: [p])
        let changed = doc.applyMarkdownShortcut(in: p.id)
        #expect(changed)
        #expect(doc.blocks[0].kind == expected)
        #expect(doc.blocks[0].text == "")
    }

    @Test("--- wird zum Trenner mit neuem Absatz dahinter")
    func dividerShortcut() {
        let p = Block(.paragraph, text: "---")
        var doc = BlockDocument(blocks: [p])
        doc.applyMarkdownShortcut(in: p.id)
        #expect(doc.blocks.map(\.kind) == [.divider, .paragraph])
    }

    @Test("Einrücken nicht tiefer als Vorgänger + 1")
    func indentLimit() {
        let a = Block(.bulletedListItem, text: "a")
        let b = Block(.bulletedListItem, text: "b")
        var doc = BlockDocument(blocks: [a, b])
        doc.indent(b.id, by: 1)
        doc.indent(b.id, by: 1)
        #expect(doc.blocks[1].indent == 1)
        doc.indent(a.id, by: 1)
        #expect(doc.blocks[0].indent == 0)
    }

    @Test("Leeres Dokument bekommt immer einen Absatz")
    func neverEmpty() {
        #expect(BlockDocument(blocks: []).blocks.count == 1)
    }
}
