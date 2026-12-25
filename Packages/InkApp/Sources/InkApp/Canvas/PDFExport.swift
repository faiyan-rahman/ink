import InkCore
import PDFKit
import SwiftUI
import UIKit

/// Schreibt ein Notizbuch als druckfertiges PDF: Tinte und Text bleiben Vektoren,
/// also auch beim Drucken scharf. Kapitel und Lesezeichen werden zur PDF-Gliederung.
@MainActor
enum NotebookPDF {
    struct Options {
        /// Die Seiten im PDF.
        var pages: [Page]
        /// Alle Seiten des Notizbuchs: Sie bestimmen die Seitenzahlen der Gliederung.
        var allPages: [Page]
        var title: String
        var cover: CoverStyle
        var coverPhoto: UUID?
        /// Linien, Raster und Papierfarbe mitdrucken.
        var includesPaper: Bool
    }

    static func write(_ options: Options, contents: (Page) -> PageContent, to url: URL) throws {
        let first = options.pages.first
        let bounds = CGRect(x: 0, y: 0, width: first?.width ?? Page.a4.width, height: first?.height ?? Page.a4.height)
        var sources: [UUID: PDFDocument] = [:]
        try UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: url) { context in
            for page in options.pages {
                let size = CGSize(width: page.width, height: page.height)
                let rect = CGRect(origin: .zero, size: size)
                context.beginPage(withBounds: rect, pageInfo: [:])
                let ctx = context.cgContext
                if let ref = page.pdfRef {
                    // Die Original-PDF bleibt Vektor: Text bleibt scharf und auswählbar.
                    if sources[ref.documentID] == nil, let url = PDFFiles.shared.localURL(for: ref.documentID) {
                        sources[ref.documentID] = PDFDocument(url: url)
                    }
                    if let source = sources[ref.documentID]?.page(at: ref.pageIndex) {
                        PDFRendering.draw(source, in: ctx, size: size)
                    }
                } else if page.template == PaperSpec.coverTemplate {
                    drawCover(options, size: size)
                } else if options.includesPaper {
                    PaperRenderer.draw(PaperSpec(encoded: page.template), in: ctx, size: size, dirty: rect)
                } else {
                    ctx.setFillColor(UIColor.white.cgColor)
                    ctx.fill(rect)
                }
                let content = contents(page)
                for stroke in content.strokes {
                    InkRenderer.fill(InkRenderer.path(for: stroke), stroke: stroke, in: ctx)
                }
                for element in content.elements {
                    ElementStyle.draw(element, in: ctx)
                }
            }
        }
        addOutline(options, to: url)
    }

    private static func drawCover(_ options: Options, size: CGSize) {
        let renderer = ImageRenderer(content:
            CoverSurface(style: options.cover, title: options.title.isEmpty ? "Ohne Titel" : options.title, photoID: options.coverPhoto)
                .frame(width: size.width, height: size.height))
        renderer.scale = 3
        renderer.uiImage?.draw(in: CGRect(origin: .zero, size: size))
    }

    /// Gliederung im PDF. Scheitert das, bleibt das PDF eben ohne – es ist schon fertig.
    private static func addOutline(_ options: Options, to url: URL) {
        let pages = options.pages
        let entries = NotebookIndex.entries(in: options.allPages).filter { entry in
            pages.contains { $0.id == entry.id }
        }
        guard !entries.isEmpty, let document = PDFDocument(url: url) else { return }
        let root = PDFOutline()
        for entry in entries {
            guard let index = pages.firstIndex(where: { $0.id == entry.id }),
                  let target = document.page(at: index)
            else { continue }
            let item = PDFOutline()
            item.label = entry.label
            item.destination = PDFDestination(page: target, at: CGPoint(x: 0, y: target.bounds(for: .mediaBox).height))
            root.insertChild(item, at: root.numberOfChildren)
        }
        document.outlineRoot = root
        let outlined = url.deletingLastPathComponent().appendingPathComponent("outlined-" + url.lastPathComponent)
        guard document.write(to: outlined) else { return }
        _ = try? FileManager.default.replaceItemAt(url, withItemAt: outlined)
    }
}

/// Einstellungen und Ergebnis des PDF-Exports.
struct PDFExportSheet: View {
    let model: LibraryModel
    let notebookID: UUID
    let editor: InkEditorModel

    private enum Range: String, CaseIterable, Identifiable {
        case all = "Alle Seiten"
        case current = "Nur diese Seite"
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var range = Range.all
    @State private var includesCover = true
    @State private var includesPaper = true
    @State private var isWorking = false
    @State private var result: URL?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Umfang") {
                    Picker("Umfang", selection: $range) {
                        ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if range == .all, NotebookIndex.hasCover(model.pages(in: notebookID)) {
                        Toggle("Deckblatt", isOn: $includesCover).tint(Esro.indigo)
                    }
                }
                Section {
                    Toggle("Papier mitdrucken", isOn: $includesPaper).tint(Esro.indigo)
                } footer: {
                    Text("Aus: deine Schrift auf Weiß, ohne Linien, Raster und Papierfarbe. PDF-Seiten bleiben immer erhalten.")
                }
                Section {
                    if isWorking {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("PDF wird erstellt …")
                        }
                    } else if let result {
                        ShareLink(item: result) {
                            Label("PDF sichern oder teilen", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Button("PDF erstellen", systemImage: "doc.richtext") {
                            Task { await export() }
                        }
                    }
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Als PDF exportieren")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .onChange(of: range) { _, _ in reset() }
            .onChange(of: includesCover) { _, _ in reset() }
            .onChange(of: includesPaper) { _, _ in reset() }
        }
    }

    private func reset() {
        result = nil
        message = nil
    }

    private func selectedPages() -> [Page] {
        let all = model.pages(in: notebookID)
        switch range {
        case .current:
            return all.filter { $0.id == editor.currentPageID }
        case .all:
            return includesCover ? all : all.filter { $0.template != PaperSpec.coverTemplate }
        }
    }

    private func export() async {
        isWorking = true
        defer { isWorking = false }
        message = nil
        editor.saveNow()

        let pages = selectedPages()
        guard !pages.isEmpty else {
            message = "Hier gibt es keine Seite zum Exportieren."
            return
        }
        // Bilder holen, die nur in der Cloud liegen.
        var imageIDs = Set(pages.flatMap { editor.pageContent(for: $0).elements.compactMap(\.imageID) })
        if let photo = model.notebook(notebookID)?.coverPhotoID, pages.contains(where: { $0.template == PaperSpec.coverTemplate }) {
            imageIDs.insert(photo)
        }
        await model.loadImages(imageIDs)
        // Dasselbe für die Original-PDFs.
        let pdfIDs = Set(pages.compactMap(\.pdfDocumentID))
        await model.loadPDFs(pdfIDs)
        let missingPDFs = pdfIDs.filter { PDFFiles.shared.localURL(for: $0) == nil }.count
        guard missingPDFs == 0 else {
            message = "Die Original-PDF ist gerade nicht erreichbar. Prüfe die Verbindung und versuche es erneut."
            return
        }
        // Einen Moment geben, damit der Fortschritt zu sehen ist: Das Zeichnen blockiert kurz.
        try? await Task.sleep(for: .milliseconds(60))

        let notebook = model.notebook(notebookID)
        let title = notebook?.title ?? ""
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(NotebookIndex.pdfFileName(title: title))
        do {
            try NotebookPDF.write(
                NotebookPDF.Options(
                    pages: pages,
                    allPages: model.pages(in: notebookID),
                    title: title,
                    cover: notebook.map(CoverStyle.of) ?? .nebula,
                    coverPhoto: notebook?.coverPhotoID,
                    includesPaper: includesPaper),
                contents: { editor.pageContent(for: $0) },
                to: url)
            result = url
            let missing = imageIDs.filter { PageImages.shared.image($0) == nil }.count
            if missing > 0 {
                message = "\(missing) Bilder waren nicht erreichbar und fehlen im PDF. Prüfe die Verbindung."
            }
        } catch {
            message = "Das PDF konnte nicht erstellt werden: \(error.localizedDescription)"
        }
    }
}
