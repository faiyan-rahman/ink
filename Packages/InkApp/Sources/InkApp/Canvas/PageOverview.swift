import InkCore
import SwiftUI
import UIKit

enum PageOverviewTab: String, CaseIterable, Identifiable {
    case pages = "Seiten"
    case sections = "Inhalt"
    case bookmarks = "Lesezeichen"

    var id: String { rawValue }
}

/// Übersicht eines Notizbuchs: alle Seiten, das Inhaltsverzeichnis und die
/// Lesezeichen. Antippen springt hin, gedrückt halten zeigt die Aktionen.
struct PageOverviewSheet: View {
    let model: LibraryModel
    let notebookID: UUID
    let editor: InkEditorModel
    let onSelect: (UUID) -> Void
    let onAdd: () -> Void

    @State private var tab: PageOverviewTab
    @State private var namingPage: Page?
    @State private var sectionName = ""
    @Environment(\.dismiss) private var dismiss

    init(
        model: LibraryModel,
        notebookID: UUID,
        editor: InkEditorModel,
        initialTab: PageOverviewTab,
        onSelect: @escaping (UUID) -> Void,
        onAdd: @escaping () -> Void
    ) {
        self.model = model
        self.notebookID = notebookID
        self.editor = editor
        self.onSelect = onSelect
        self.onAdd = onAdd
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch tab {
                case .pages:
                    pageGrid
                case .sections:
                    indexList(
                        NotebookIndex.sections(in: model.pages(in: notebookID)),
                        emptyTitle: "Noch keine Kapitel",
                        emptyHint: "Halte eine Seite in der Übersicht gedrückt und wähle „Kapitel benennen“.",
                        emptyImage: "list.bullet")
                case .bookmarks:
                    indexList(
                        NotebookIndex.bookmarks(in: model.pages(in: notebookID)),
                        emptyTitle: "Noch keine Lesezeichen",
                        emptyHint: "Tippe beim Schreiben oben auf das Lesezeichen.",
                        emptyImage: "bookmark")
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Ansicht", selection: $tab) {
                        ForEach(PageOverviewTab.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .alert(
                "Kapitel benennen",
                isPresented: Binding(get: { namingPage != nil }, set: { if !$0 { namingPage = nil } })
            ) {
                TextField("Kapitelname", text: $sectionName)
                Button("Sichern") {
                    if let namingPage { model.setSectionTitle(sectionName, on: namingPage) }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Die Seite erscheint damit im Inhaltsverzeichnis. Leer lassen entfernt den Namen.")
            }
        }
    }

    @ViewBuilder
    private func indexList(
        _ entries: [NotebookIndex.Entry],
        emptyTitle: String,
        emptyHint: String,
        emptyImage: String
    ) -> some View {
        if entries.isEmpty {
            ContentUnavailableView(emptyTitle, systemImage: emptyImage, description: Text(emptyHint))
        } else {
            List(entries) { entry in
                Button {
                    onSelect(entry.id)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        if entry.isBookmarked {
                            Image(systemName: "bookmark.fill").foregroundStyle(Esro.indigo)
                        }
                        Text(entry.label).lineLimit(1)
                        Spacer()
                        Text("\(entry.pageNumber)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func caption(index: Int, page: Page) -> String {
        if page.template == PaperSpec.coverTemplate { return "Deckblatt" }
        let number = NotebookIndex.hasCover(model.pages(in: notebookID)) ? index : index + 1
        if let title = page.sectionTitle { return "\(number) · \(title)" }
        return "\(number)"
    }

    private var pageGrid: some View {
        let notebook = model.notebook(notebookID)
        let pages = model.pages(in: notebookID)
        return ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 22)], spacing: 26) {
                    ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                        Button {
                            onSelect(page.id)
                            dismiss()
                        } label: {
                            VStack(spacing: 8) {
                                PageThumbnail(page: page, notebook: notebook, editor: editor)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .stroke(index == editor.currentPageIndex ? Esro.indigo : .clear, lineWidth: 3)
                                            .padding(-5)
                                    }
                                    .overlay(alignment: .topTrailing) {
                                        if page.isBookmarked {
                                            Image(systemName: "bookmark.fill")
                                                .foregroundStyle(Esro.indigo)
                                                .padding(6)
                                        }
                                    }
                                Text(caption(index: index, page: page))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(PressableStyle())
                        .contextMenu {
                            if page.template != PaperSpec.coverTemplate {
                                Button(
                                    page.isBookmarked ? "Lesezeichen entfernen" : "Lesezeichen setzen",
                                    systemImage: page.isBookmarked ? "bookmark.slash" : "bookmark"
                                ) {
                                    model.setBookmark(!page.isBookmarked, on: page)
                                }
                                Button("Kapitel benennen …", systemImage: "textformat") {
                                    sectionName = page.sectionTitle ?? ""
                                    namingPage = page
                                }
                                Button("Seite löschen", systemImage: "trash", role: .destructive) {
                                    model.deletePage(page)
                                }
                            }
                        }
                    }

                    Button {
                        onAdd()
                        dismiss()
                    } label: {
                        VStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                                .aspectRatio(pages.last.map { $0.width / $0.height } ?? 0.75, contentMode: .fit)
                                .overlay(Image(systemName: "plus").font(.title))
                            Text("Neue Seite").font(.caption.weight(.medium))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(PressableStyle())
                }
                .padding(24)
            }
    }
}

struct PageThumbnail: View {
    let page: Page
    let notebook: Notebook?
    let editor: InkEditorModel

    @State private var image: UIImage?

    var body: some View {
        Group {
            if page.template == PaperSpec.coverTemplate {
                CoverPageView(style: notebook.map(CoverStyle.of) ?? .nebula, title: notebook?.title ?? "", photoID: notebook?.coverPhotoID)
            } else if let image {
                Image(uiImage: image).resizable()
            } else {
                Color(uiColor: .secondarySystemBackground)
            }
        }
        .aspectRatio(page.width / page.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .shadow(color: .black.opacity(0.14), radius: 6, y: 3)
        .task(id: page.id) {
            if page.template != PaperSpec.coverTemplate {
                image = editor.thumbnail(for: page, width: 300)
            }
        }
    }
}
