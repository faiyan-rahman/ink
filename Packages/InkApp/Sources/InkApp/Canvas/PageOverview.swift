import InkCore
import SwiftUI
import UIKit

/// Übersicht aller Seiten eines Notizbuchs: antippen springt hin,
/// gedrückt halten löscht, "+" hängt eine Seite an.
struct PageOverviewSheet: View {
    let model: LibraryModel
    let notebookID: UUID
    let editor: InkEditorModel
    let onSelect: (UUID) -> Void
    let onAdd: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let notebook = model.notebook(notebookID)
        let pages = model.pages(in: notebookID)
        NavigationStack {
            ScrollView {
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
                                Text(index == 0 ? "Deckblatt" : "\(index)")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(PressableStyle())
                        .contextMenu {
                            if index > 0 {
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
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Seiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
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
                CoverPageView(style: notebook.map(CoverStyle.of) ?? .nebula, title: notebook?.title ?? "")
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
