import Foundation

/// Wohin der Cursor nach einer Bearbeitung soll.
public struct BlockFocus: Hashable, Sendable {
    public var blockID: UUID
    /// Cursorposition in Zeichen (Character), nicht UTF-16.
    public var offset: Int

    public init(blockID: UUID, offset: Int) {
        self.blockID = blockID
        self.offset = offset
    }
}

/// Die Editier-Regeln des Notizen-Editors, unabhängig von SwiftUI.
/// So sind sie testbar, und die View muss nur Tastendrücke weiterreichen.
///
/// Verhalten wie bei Notion:
/// - Enter teilt den Block; Listen setzen sich fort, Überschriften werden zu Absatz.
/// - Enter in einem LEEREN Listenpunkt beendet die Liste (→ Absatz).
/// - Backspace am Anfang eines formatierten Blocks macht ihn erst zum Absatz,
///   am Anfang eines Absatzes verschmilzt er mit dem vorherigen Block.
/// - Markdown-Kürzel am Zeilenanfang ("# ", "- ", "[] ", "> ", "```", "---")
///   wandeln einen Absatz um.
public struct BlockDocument: Hashable, Sendable {
    public var blocks: [Block]

    public init(blocks: [Block]) {
        self.blocks = blocks.isEmpty ? [Block(.paragraph)] : blocks
    }

    public func index(of id: UUID) -> Int? {
        blocks.firstIndex { $0.id == id }
    }

    // MARK: Enter

    /// Enter an Position `offset` im Block `id`.
    @discardableResult
    public mutating func splitBlock(id: UUID, at offset: Int) -> BlockFocus? {
        guard let i = index(of: id) else { return nil }
        let block = blocks[i]

        switch block.kind {
        case .code:
            // Im Code-Block ist Enter ein Zeilenumbruch.
            insertText("\n", inBlock: id, at: offset)
            return BlockFocus(blockID: id, offset: offset + 1)
        case .divider, .image, .unknown:
            let new = Block(.paragraph)
            blocks.insert(new, at: i + 1)
            return BlockFocus(blockID: new.id, offset: 0)
        default:
            break
        }

        // Leerer Listenpunkt + Enter → Liste verlassen
        if block.kind.isListItem && block.text.isEmpty {
            if block.indent > 0 {
                blocks[i].indent -= 1
            } else {
                blocks[i].kind = .paragraph
            }
            return BlockFocus(blockID: id, offset: 0)
        }

        let (head, tail) = Self.split(block.text, at: offset)
        blocks[i].text = head

        let nextKind: Block.Kind
        switch block.kind {
        case .bulletedListItem, .numberedListItem, .quote: nextKind = block.kind
        case .todo: nextKind = .todo(checked: false)
        default: nextKind = .paragraph
        }
        let new = Block(nextKind, text: tail, indent: block.indent)
        blocks.insert(new, at: i + 1)
        return BlockFocus(blockID: new.id, offset: 0)
    }

    // MARK: Backspace am Blockanfang

    @discardableResult
    public mutating func backspaceAtStart(of id: UUID) -> BlockFocus? {
        guard let i = index(of: id) else { return nil }
        let block = blocks[i]

        // 0. Atomarer Block (Trenner, Bild): ganz entfernen
        if block.kind.isAtomic {
            blocks.remove(at: i)
            if blocks.isEmpty { blocks = [Block(.paragraph)] }
            let target = blocks[max(0, i - 1)]
            return BlockFocus(blockID: target.id, offset: target.text.count)
        }
        // 1. Einrückung zurücknehmen
        if block.kind.isListItem && block.indent > 0 {
            blocks[i].indent -= 1
            return BlockFocus(blockID: id, offset: 0)
        }
        // 2. Formatierung entfernen
        if block.kind != .paragraph {
            blocks[i].kind = .paragraph
            blocks[i].indent = 0
            return BlockFocus(blockID: id, offset: 0)
        }
        // 3. Mit vorherigem Block verschmelzen
        guard i > 0 else { return BlockFocus(blockID: id, offset: 0) }
        let previous = blocks[i - 1]
        if previous.kind.isAtomic {
            // Trenner/Bild davor: den entfernen statt zu verschmelzen
            blocks.remove(at: i - 1)
            return BlockFocus(blockID: id, offset: 0)
        }
        let caret = previous.text.count
        blocks[i - 1].text += block.text
        blocks.remove(at: i)
        return BlockFocus(blockID: previous.id, offset: caret)
    }

    // MARK: Markdown-Kürzel

    /// Nach jeder Texteingabe in einem Absatz aufrufen. Gibt `true` zurück,
    /// wenn der Block umgewandelt wurde.
    @discardableResult
    public mutating func applyMarkdownShortcut(in id: UUID) -> Bool {
        guard let i = index(of: id), blocks[i].kind == .paragraph else { return false }
        let text = blocks[i].text

        let shortcuts: [(prefix: String, kind: Block.Kind)] = [
            ("### ", .heading(level: 3)),
            ("## ", .heading(level: 2)),
            ("# ", .heading(level: 1)),
            ("- [ ] ", .todo(checked: false)),
            ("[] ", .todo(checked: false)),
            ("- ", .bulletedListItem),
            ("* ", .bulletedListItem),
            ("1. ", .numberedListItem),
            ("> ", .quote),
        ]
        for (prefix, kind) in shortcuts where text.hasPrefix(prefix) {
            blocks[i].kind = kind
            blocks[i].text = String(text.dropFirst(prefix.count))
            return true
        }
        if text == "---" {
            blocks[i] = Block(id: blocks[i].id, .divider)
            blocks.insert(Block(.paragraph), at: i + 1)
            return true
        }
        // "``` " oder "```swift " → Code-Block
        if text.hasPrefix("```"), text.hasSuffix(" ") {
            let language = text.dropFirst(3).trimmingCharacters(in: .whitespaces)
            if !language.contains(" ") {
                blocks[i].kind = .code(language: language.isEmpty ? nil : language)
                blocks[i].text = ""
                return true
            }
        }
        return false
    }

    // MARK: Sonstiges

    public mutating func indent(_ id: UUID, by delta: Int) {
        guard let i = index(of: id), blocks[i].kind.isListItem else { return }
        let maxAllowed = i == 0 ? 0 : blocks[i - 1].indent + 1 // nicht tiefer als Vorgänger + 1
        blocks[i].indent = max(0, min(blocks[i].indent + delta, maxAllowed, Block.maxIndent))
    }

    public mutating func toggleTodo(_ id: UUID) {
        guard let i = index(of: id), case .todo(let checked) = blocks[i].kind else { return }
        blocks[i].kind = .todo(checked: !checked)
    }

    public mutating func insertText(_ string: String, inBlock id: UUID, at offset: Int) {
        guard let i = index(of: id) else { return }
        let (head, tail) = Self.split(blocks[i].text, at: offset)
        blocks[i].text = head + string + tail
    }

    static func split(_ text: String, at offset: Int) -> (String, String) {
        let clamped = max(0, min(offset, text.count))
        let idx = text.index(text.startIndex, offsetBy: clamped)
        return (String(text[..<idx]), String(text[idx...]))
    }
}
