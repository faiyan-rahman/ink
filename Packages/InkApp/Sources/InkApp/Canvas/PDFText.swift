import InkCore
import PDFKit
import SwiftUI
import UIKit

/// Ein Treffer in einer PDF. Die Rechtecke sind in Seiten-Koordinaten der Notizseite,
/// Ursprung oben links.
struct PDFSearchHit: Identifiable, Sendable {
    let id = UUID()
    let pageID: UUID
    let pageNumber: Int
    let snippet: String
    let rects: [CGRect]
}

extension PDFRendering {
    /// Rechtecke einer Auswahl, eines je Zeile, wie man die Seite sieht: Zuschnitt und
    /// Drehung der PDF sind berücksichtigt, Ursprung oben links.
    static func displayRects(for selection: PDFSelection, on page: PDFPage) -> [CGRect] {
        let transform = page.transform(for: .cropBox)
        let height = displaySize(of: page).height
        return selection.selectionsByLine().compactMap { line -> CGRect? in
            let box = line.bounds(for: page)
            guard !box.isEmpty else { return nil }
            let shown = box.applying(transform)
            return CGRect(x: shown.minX, y: height - shown.maxY, width: shown.width, height: shown.height)
        }
    }

    /// Stelle auf der Notizseite (Ursprung oben links) als Punkt auf der PDF-Seite.
    static func pagePoint(from point: CGPoint, on page: PDFPage) -> CGPoint {
        let height = displaySize(of: page).height
        return CGPoint(x: point.x, y: height - point.y).applying(page.transform(for: .cropBox).inverted())
    }

    /// Durchsucht eine Datei. Läuft im Hintergrund, mit einer eigenen Kopie des Dokuments.
    static func search(url: URL, query: String, pages: [(index: Int, pageID: UUID, number: Int)], limit: Int) -> [PDFSearchHit] {
        guard let document = PDFDocument(url: url) else { return [] }
        let byIndex = Dictionary(pages.map { ($0.index, $0) }, uniquingKeysWith: { first, _ in first })
        var hits: [PDFSearchHit] = []
        for selection in document.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive]) {
            guard hits.count < limit, let page = selection.pages.first else { continue }
            let index = document.index(for: page)
            // Seiten, die im Notizbuch gelöscht wurden, zählen nicht.
            guard let target = byIndex[index] else { continue }
            let context = (selection.copy() as? PDFSelection) ?? selection
            context.extendForLineBoundaries()
            hits.append(PDFSearchHit(
                pageID: target.pageID,
                pageNumber: target.number,
                snippet: PDFSearchText.snippet(context.string ?? query, around: query),
                rects: displayRects(for: selection, on: page)))
        }
        return hits
    }

    /// Hat die Datei überhaupt Text? Scans bestehen oft nur aus Bildern.
    static func hasText(url: URL) -> Bool {
        guard let document = PDFDocument(url: url) else { return false }
        for index in 0..<min(document.pageCount, 30) {
            let text = document.page(at: index)?.string ?? ""
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        }
        return false
    }
}

/// Text auf einer PDF-Seite auswählen.
@MainActor
final class PDFTextSelector {
    private let ref: PDFPageRef
    private var page: PDFPage?
    private var anchor: CGPoint?
    private(set) var text = ""
    private(set) var rects: [CGRect] = []

    init(ref: PDFPageRef) {
        self.ref = ref
    }

    private func loadedPage() -> PDFPage? {
        if let page { return page }
        guard let url = PDFFiles.shared.localURL(for: ref.documentID),
              let loaded = PDFDocument(url: url)?.page(at: ref.pageIndex)
        else { return nil }
        page = loaded
        return loaded
    }

    /// Auswahl beginnt: das Wort unter dem Finger.
    func begin(at point: CGPoint) {
        guard let page = loadedPage() else { return }
        let position = PDFRendering.pagePoint(from: point, on: page)
        anchor = position
        apply(page.selectionForWord(at: position), on: page)
    }

    /// Auswahl wächst bis zu dieser Stelle.
    func extend(to point: CGPoint) {
        guard let page = loadedPage(), let anchor else { return }
        let position = PDFRendering.pagePoint(from: point, on: page)
        apply(page.selection(from: anchor, to: position), on: page)
    }

    func clear() {
        anchor = nil
        text = ""
        rects = []
    }

    private func apply(_ selection: PDFSelection?, on page: PDFPage) {
        guard let selection, let string = selection.string, !string.isEmpty else { return }
        text = string
        rects = PDFRendering.displayRects(for: selection, on: page)
    }
}

/// Die laufende Suche in einem Notizbuch.
struct PDFSearchSession: Equatable {
    let query: String
    let hits: [PDFSearchHit]
    var cursor: SearchCursor

    static func == (a: PDFSearchSession, b: PDFSearchSession) -> Bool {
        a.query == b.query && a.cursor == b.cursor && a.hits.map(\.id) == b.hits.map(\.id)
    }

    var current: PDFSearchHit? {
        hits.indices.contains(cursor.index) ? hits[cursor.index] : nil
    }
}

/// Suchen: Treffer als Liste, antippen springt hin.
struct PDFSearchSheet: View {
    let model: LibraryModel
    let notebookID: UUID
    let editor: InkEditorModel

    @State private var query = ""
    @State private var hits: [PDFSearchHit] = []
    @State private var isSearching = false
    @State private var hasSearched = false
    @State private var hasNoText = false
    @State private var task: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss

    private static let limit = 300

    var body: some View {
        NavigationStack {
            List {
                if isSearching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Wird durchsucht …")
                    }
                } else if hasSearched, hits.isEmpty {
                    Text(hasNoText
                        ? "Diese PDF besteht nur aus Bildern, zum Beispiel ein Scan. Darin gibt es keinen Text zum Suchen."
                        : "Nichts gefunden.")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(hits.enumerated()), id: \.element.id) { offset, hit in
                    Button {
                        select(offset)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(hit.pageNumber)")
                                .font(.footnote.monospacedDigit().weight(.semibold))
                                .foregroundStyle(Esro.indigo)
                                .frame(width: 34, alignment: .trailing)
                            Text(hit.snippet)
                                .font(.subheadline)
                                .lineLimit(2)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if hits.count >= Self.limit {
                    Text("Es werden die ersten \(Self.limit) Treffer gezeigt.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "In der PDF suchen")
            .onSubmit(of: .search) { search() }
            .onChange(of: query) { _, _ in scheduleSearch() }
            .navigationTitle(hits.isEmpty ? "Suchen" : "\(hits.count) Treffer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
        .onAppear {
            if let session = editor.searchSession {
                query = session.query
                hits = session.hits
                hasSearched = true
            }
        }
        .onDisappear { task?.cancel() }
    }

    /// Sucht kurz nach der letzten Eingabe, nicht bei jedem Buchstaben.
    private func scheduleSearch() {
        task?.cancel()
        task = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            search()
        }
    }

    private func search() {
        guard let cleaned = PDFSearchText.cleanedQuery(query) else {
            hits = []
            hasSearched = false
            return
        }
        // Seitenzahlen wie in der App, gruppiert nach Datei.
        let pages = model.pages(in: notebookID)
        let hasCover = NotebookIndex.hasCover(pages)
        var byDocument: [UUID: [(index: Int, pageID: UUID, number: Int)]] = [:]
        for (offset, page) in pages.enumerated() {
            guard let ref = page.pdfRef else { continue }
            byDocument[ref.documentID, default: []].append((ref.pageIndex, page.id, hasCover ? offset : offset + 1))
        }
        isSearching = true
        let limit = Self.limit
        task?.cancel()
        task = Task {
            var found: [PDFSearchHit] = []
            var anyText = false
            for (documentID, entries) in byDocument {
                guard let url = await PDFFiles.shared.url(for: documentID) else { continue }
                let (hits, hasText) = await Task.detached(priority: .userInitiated) {
                    (PDFRendering.search(url: url, query: cleaned, pages: entries, limit: limit), PDFRendering.hasText(url: url))
                }.value
                found += hits
                anyText = anyText || hasText
            }
            guard !Task.isCancelled else { return }
            hits = found.sorted { $0.pageNumber < $1.pageNumber }
            hasNoText = !anyText
            hasSearched = true
            isSearching = false
        }
    }

    private func select(_ index: Int) {
        guard let cleaned = PDFSearchText.cleanedQuery(query) else { return }
        editor.startSearch(PDFSearchSession(query: cleaned, hits: hits, cursor: SearchCursor(count: hits.count, index: index)))
        dismiss()
    }
}

/// Leiste während einer Suche: von Treffer zu Treffer springen.
struct PDFSearchBar: View {
    let editor: InkEditorModel
    let session: PDFSearchSession
    let onList: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onList) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                    Text(session.query).lineLimit(1)
                    Text(session.cursor.label)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 10)
                .frame(height: 36)
            }
            .buttonStyle(.plain)
            icon("Voriger Treffer", "chevron.up") { editor.moveSearch(forward: false) }
            icon("Nächster Treffer", "chevron.down") { editor.moveSearch(forward: true) }
            icon("Suche beenden", "xmark") { editor.endSearch() }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .esroGlass(in: Capsule())
    }

    private func icon(_ title: String, _ systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.footnote.weight(.semibold))
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Leiste für ausgewählten PDF-Text.
struct PDFTextBar: View {
    let editor: InkEditorModel

    @State private var copied = false

    var body: some View {
        HStack(spacing: 4) {
            action(copied ? "Kopiert" : "Kopieren", copied ? "checkmark" : "doc.on.doc") {
                editor.copySelectedText()
                copied = true
            }
            action("Markieren", "highlighter") { editor.highlightSelectedText() }
            action("Als Notiz", "note.text") { editor.noteFromSelectedText() }
            action("Fertig", "xmark") { editor.clearTextSelection() }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .esroGlass(in: Capsule())
    }

    private func action(_ title: String, _ systemImage: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: systemImage)
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
    }
}
