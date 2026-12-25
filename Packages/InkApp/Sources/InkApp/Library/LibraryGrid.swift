import InkCore
import SwiftUI
import UIKit

/// Rechte Seite der Bibliothek: Planeten/Monde und Notizbücher als Raster.
struct LibraryGrid: View {
    let model: LibraryModel
    let selection: LibrarySelection
    let zoom: Namespace.ID
    let onSelect: (LibrarySelection) -> Void
    let onNew: (LibrarySheet) -> Void

    private var folder: Folder? {
        guard case .folder(let id) = selection else { return nil }
        return model.folder(id)
    }

    private var isMoon: Bool { folder?.parentID != nil }

    private var title: String {
        switch selection {
        case .all: return "Alle Notizbücher"
        case .recent: return "Zuletzt geöffnet"
        case .trash: return "Papierkorb"
        case .folder: return folder?.name ?? "Planet"
        }
    }

    private var tiles: [Folder] {
        switch selection {
        case .all: return model.planets
        case .folder(let id): return model.moons(of: id)
        case .recent, .trash: return []
        }
    }

    private var books: [Notebook] {
        switch selection {
        case .all: return model.notebooks
        case .recent: return model.recent
        case .trash: return model.deletedNotebooks
        case .folder(let id): return model.notebooks(in: id)
        }
    }

    private var isEmpty: Bool {
        tiles.isEmpty && books.isEmpty && (selection != .trash || model.deletedFolders.isEmpty)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if let folder {
                    PlanetHero(
                        folder: folder,
                        moons: model.moons(of: folder.id),
                        count: isMoon ? model.notebooks(in: folder.id).count : model.notebookCount(inPlanet: folder.id),
                        parentName: folder.parentID.flatMap { model.folder($0)?.name }
                    )
                }

                if !tiles.isEmpty {
                    SectionTitle(text: folder == nil ? "PLANETEN" : "MONDE")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 16)], spacing: 16) {
                        ForEach(tiles) { item in
                            Button {
                                withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
                                    onSelect(.folder(item.id))
                                }
                            } label: {
                                PlanetTile(folder: item, moons: model.moons(of: item.id), count: model.notebookCount(inPlanet: item.id))
                            }
                            .buttonStyle(PressableStyle())
                            .contextMenu {
                                Button("In den Papierkorb", systemImage: "trash", role: .destructive) {
                                    model.delete(item)
                                }
                            }
                        }
                    }
                }

                if selection == .trash, !model.deletedFolders.isEmpty {
                    SectionTitle(text: "PLANETEN")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 16)], spacing: 16) {
                        ForEach(model.deletedFolders) { item in
                            PlanetTile(folder: item, moons: [], count: 0)
                                .opacity(0.6)
                                .contextMenu {
                                    Button("Wiederherstellen", systemImage: "arrow.uturn.backward") {
                                        model.restore(item)
                                    }
                                }
                        }
                    }
                }

                if !books.isEmpty {
                    SectionTitle(text: "NOTIZBÜCHER")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 24)], spacing: 28) {
                        ForEach(books) { notebook in
                            if selection == .trash {
                                BookCell(notebook: notebook)
                                    .opacity(0.7)
                                    .contextMenu {
                                        Button("Wiederherstellen", systemImage: "arrow.uturn.backward") {
                                            model.restore(notebook)
                                        }
                                    }
                            } else {
                                NavigationLink(value: NotebookRoute(id: notebook.id)) {
                                    BookCell(notebook: notebook)
                                        .zoomSource(id: notebook.id, in: zoom)
                                }
                                .buttonStyle(PressableStyle())
                                .contextMenu {
                                    Button("In den Papierkorb", systemImage: "trash", role: .destructive) {
                                        model.delete(notebook)
                                    }
                                }
                            }
                        }
                    }
                }

                if isEmpty {
                    emptyState
                        .frame(maxWidth: .infinity)
                        .padding(.top, 50)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 40)
            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: books.map(\.id) + tiles.map(\.id))
        }
        .background(LibraryBackground())
        .navigationTitle(title)
        .toolbar {
            if selection != .trash {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Notizbuch", systemImage: "book.closed") {
                            onNew(.newNotebook(folderID: folder?.id))
                        }
                        if !isMoon {
                            Button(folder == nil ? "Planet" : "Mond", systemImage: "circle.circle") {
                                onNew(.newFolder(parentID: folder?.id))
                            }
                        }
                    } label: {
                        Label("Neu", systemImage: "plus")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        switch selection {
        case .all:
            AstronautEmptyState(title: "Willkommen an Bord", message: "Lege über „Neu“ deinen ersten Planeten\noder dein erstes Notizbuch an.")
        case .recent:
            AstronautEmptyState(title: "Noch nichts geöffnet", message: "Zuletzt geöffnete Notizbücher erscheinen hier.")
        case .trash:
            AstronautEmptyState(title: "Alles aufgeräumt", message: "Der Papierkorb ist leer.")
        case .folder:
            AstronautEmptyState(title: "Schwerelos leer", message: "Hier schwebt noch nichts.\nTippe auf „Neu“, um ein Notizbuch anzulegen.")
        }
    }
}

// MARK: - Bausteine

/// Kopf einer Planeten-Seite: großer Planet mit Monden.
struct PlanetHero: View {
    let folder: Folder
    let moons: [Folder]
    let count: Int
    let parentName: String?

    var body: some View {
        let kind = PlanetKind.of(folder)
        HStack(spacing: 24) {
            PlanetWithMoons(kind: kind, moons: moons.map(PlanetKind.of), planetSize: 110)
                .frame(width: 180, height: 170)
            VStack(alignment: .leading, spacing: 6) {
                Text(kind.name.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.6)
                Text(details)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
    }

    private var details: String {
        var parts = ["\(count) \(count == 1 ? "Notizbuch" : "Notizbücher")"]
        if !moons.isEmpty { parts.append("\(moons.count) \(moons.count == 1 ? "Mond" : "Monde")") }
        if let parentName { parts.append("Mond von \(parentName)") }
        return parts.joined(separator: " · ")
    }
}

struct PlanetTile: View {
    let folder: Folder
    let moons: [Folder]
    let count: Int

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let kind = PlanetKind.of(folder)
        VStack(spacing: 4) {
            PlanetWithMoons(kind: kind, moons: moons.map(PlanetKind.of), planetSize: 88)
                .frame(height: 124)
            Text(folder.name)
                .font(.headline)
                .lineLimit(1)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, 10)
        .background {
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            ZStack {
                shape.fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color(uiColor: .secondarySystemGroupedBackground))
                shape.fill(RadialGradient(colors: [kind.glow.opacity(0.28), .clear], center: UnitPoint(x: 0.5, y: 0.36), startRadius: 0, endRadius: 110))
            }
            .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.06), radius: 12, y: 6)
        }
    }

    private var subtitle: String {
        var text = "\(count) \(count == 1 ? "Notizbuch" : "Notizbücher")"
        if !moons.isEmpty { text += " · \(moons.count) \(moons.count == 1 ? "Mond" : "Monde")" }
        return text
    }
}

struct BookCell: View {
    let notebook: Notebook

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NotebookCoverView(style: CoverStyle.of(notebook), title: notebook.title)
            VStack(alignment: .leading, spacing: 2) {
                Text(notebook.title.isEmpty ? "Ohne Titel" : notebook.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(notebook.clientUpdatedAt, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
    }
}

/// Platzhalter, bis der eigene Zeichen-Editor fertig ist.
struct NotebookPlaceholderView: View {
    let model: LibraryModel
    let notebookID: UUID

    var body: some View {
        let notebook = model.notebook(notebookID)
        VStack(spacing: 24) {
            if let notebook {
                PaperView(template: PaperTemplate.of(notebook), spacing: 22)
                    .frame(width: 420, height: 594)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .shadow(color: Color(hex: 0x14183C, opacity: 0.14), radius: 24, y: 14)
                    .overlay {
                        VStack(spacing: 10) {
                            Image(systemName: "pencil.and.scribble").font(.largeTitle)
                            Text("Der Zeichen-Editor kommt im nächsten Schritt.")
                        }
                        .foregroundStyle(.secondary)
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LibraryBackground())
        .navigationTitle(notebook?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let notebook { model.markOpened(notebook) }
        }
    }
}
