import Foundation

/// Wandelt Blöcke in Markdown um und zurück.
/// Gedacht für Export/Teilen, Einfügen aus der Zwischenablage und Suche –
/// gespeichert wird immer das Block-JSON, nicht der Markdown-Text.
///
/// Unterstützt bewusst nur das, was der Editor auch kann:
/// `#`–`###`, `-`/`*`/`+`, `1.`, `- [ ]`/`- [x]`, `>`, ``` ``` ```, `---`, `![alt](pfad)`.
/// Einrückung: 2 Leerzeichen (oder 1 Tab) pro Ebene.
public enum MarkdownCodec {

    // MARK: Blöcke → Markdown

    public static func markdown(from blocks: [Block]) -> String {
        var output: [String] = []
        var previous: Block?
        var numberCounters: [Int: Int] = [:] // indent → laufende Nummer

        for block in blocks {
            guard let line = render(block, numberCounters: &numberCounters) else { continue }
            if let previous {
                // Listenpunkte direkt untereinander, alles andere mit Leerzeile.
                let tight = previous.kind.isListItem && block.kind.isListItem
                output.append(tight ? "\n" : "\n\n")
            }
            output.append(line)
            if !block.kind.isListItem { numberCounters.removeAll() }
            previous = block
        }
        return output.joined()
    }

    private static func render(_ block: Block, numberCounters: inout [Int: Int]) -> String? {
        let pad = String(repeating: "  ", count: block.indent)
        switch block.kind {
        case .paragraph:
            return block.text.isEmpty ? nil : block.text
        case .heading(let level):
            return String(repeating: "#", count: level) + " " + block.text
        case .bulletedListItem:
            numberCounters = numberCounters.filter { $0.key < block.indent }
            return pad + "- " + block.text
        case .numberedListItem:
            numberCounters = numberCounters.filter { $0.key <= block.indent }
            let n = (numberCounters[block.indent] ?? 0) + 1
            numberCounters[block.indent] = n
            return pad + "\(n). " + block.text
        case .todo(let checked):
            numberCounters = numberCounters.filter { $0.key < block.indent }
            return pad + (checked ? "- [x] " : "- [ ] ") + block.text
        case .quote:
            return block.text
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { "> " + $0 }
                .joined(separator: "\n")
        case .code(let language):
            return "```" + (language ?? "") + "\n" + block.text + "\n```"
        case .divider:
            return "---"
        case .image(let path):
            return "![" + block.text + "](" + path + ")"
        case .unknown:
            return block.text.isEmpty ? nil : block.text
        }
    }

    // MARK: Markdown → Blöcke

    public static func blocks(fromMarkdown markdown: String) -> [Block] {
        let lines = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        var blocks: [Block] = []
        var paragraph: [String] = []
        var quote: [String] = []

        func flushParagraph() {
            if !paragraph.isEmpty {
                blocks.append(Block(.paragraph, text: paragraph.joined(separator: "\n")))
                paragraph.removeAll()
            }
        }
        func flushQuote() {
            if !quote.isEmpty {
                blocks.append(Block(.quote, text: quote.joined(separator: "\n")))
                quote.removeAll()
            }
        }

        var i = 0
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            defer { i += 1 }

            // Leerzeile beendet Absatz und Zitat
            if trimmed.isEmpty {
                flushParagraph(); flushQuote()
                continue
            }

            // Code-Block: alles bis zur schließenden ``` übernehmen
            if trimmed.hasPrefix("```") {
                flushParagraph(); flushQuote()
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                i += 1
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces) != "```" {
                    code.append(lines[i])
                    i += 1
                }
                blocks.append(Block(.code(language: language.isEmpty ? nil : language),
                                    text: code.joined(separator: "\n")))
                continue
            }

            // Zitat
            if trimmed.hasPrefix(">") {
                flushParagraph()
                var content = trimmed.dropFirst()
                if content.hasPrefix(" ") { content = content.dropFirst() }
                quote.append(String(content))
                continue
            }
            flushQuote()

            if let block = parseLineBlock(line) {
                flushParagraph()
                blocks.append(block)
            } else {
                paragraph.append(trimmed)
            }
        }
        flushParagraph(); flushQuote()
        return blocks
    }

    /// Erkennt einzeilige Blöcke (Überschrift, Listen, Trenner, Bild).
    /// `nil` heißt: normaler Absatztext.
    static func parseLineBlock(_ line: String) -> Block? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        if ["---", "***", "___"].contains(trimmed) {
            return Block(.divider)
        }

        // Überschriften
        for level in (1...3).reversed() {
            let prefix = String(repeating: "#", count: level) + " "
            if trimmed.hasPrefix(prefix) {
                return Block(.heading(level: level), text: String(trimmed.dropFirst(prefix.count)))
            }
        }

        // Bild: ![alt](pfad)
        if trimmed.hasPrefix("!["), trimmed.hasSuffix(")"),
           let mid = trimmed.range(of: "](") {
            let alt = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 2)..<mid.lowerBound])
            let path = String(trimmed[mid.upperBound..<trimmed.index(before: trimmed.endIndex)])
            return Block(.image(storagePath: path), text: alt)
        }

        // Listen mit Einrückung
        let indent = indentLevel(of: line)
        let content = trimmed
        for marker in ["- ", "* ", "+ "] where content.hasPrefix(marker) {
            let rest = String(content.dropFirst(marker.count))
            if rest.hasPrefix("[ ] ") || rest == "[ ]" {
                return Block(.todo(checked: false), text: String(rest.dropFirst(4)), indent: indent)
            }
            if rest.lowercased().hasPrefix("[x] ") || rest.lowercased() == "[x]" {
                return Block(.todo(checked: true), text: String(rest.dropFirst(4)), indent: indent)
            }
            return Block(.bulletedListItem, text: rest, indent: indent)
        }
        if let dot = content.firstIndex(of: "."),
           !content[..<dot].isEmpty,
           content[..<dot].allSatisfy(\.isNumber),
           content[dot...].hasPrefix(". ") {
            let rest = content[content.index(dot, offsetBy: 2)...]
            return Block(.numberedListItem, text: String(rest), indent: indent)
        }
        return nil
    }

    static func indentLevel(of line: String) -> Int {
        var spaces = 0
        for ch in line {
            if ch == " " { spaces += 1 } else if ch == "\t" { spaces += 2 } else { break }
        }
        return min(spaces / 2, Block.maxIndent)
    }
}
