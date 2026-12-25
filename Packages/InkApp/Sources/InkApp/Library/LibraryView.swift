import InkCore
import InkSync
import SwiftUI

/// Startbildschirm nach dem Login: Bibliothek mit Planeten und Notizbüchern.
struct LibraryView: View {
    let session: AppSession
    let userID: UUID
    let email: String?

    @State private var model: LibraryModel?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let model {
                LibraryShell(model: model, session: session, email: email)
            } else {
                ProgressView()
            }
        }
        .task {
            if model == nil {
                let created = LibraryModel(backend: session.backend, userID: userID)
                model = created
                await created.start()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            MissionControl.shared.sceneChanged(to: phase)
            // App kommt wieder nach vorne → gleich synchronisieren und wieder live gehen.
            if phase == .active {
                model?.syncNow()
                model?.live.resume()
            } else if phase == .background {
                model?.live.pause()
            }
        }
    }
}

enum LibrarySelection: Hashable {
    case all, recent, pdfs, study, habits, planner, knowledge, shelf, trash
    case folder(UUID)
}

enum LibrarySheet: Identifiable, Hashable {
    case newFolder(parentID: UUID?)
    case newNotebook(folderID: UUID?)
    case account
    case editFolder(UUID)
    case editNotebook(UUID)

    var id: Self { self }
}

struct NotebookRoute: Hashable, Identifiable {
    let id: UUID
}

/// Seitenleiste links, Inhalt rechts (iPad). Auf dem iPhone automatisch gestapelt.
struct LibraryShell: View {
    let model: LibraryModel
    let session: AppSession
    let email: String?

    @State private var selection: LibrarySelection? = .all
    @State private var path = NavigationPath()
    @State private var sheet: LibrarySheet?
    @State private var columns: NavigationSplitViewVisibility = .automatic
    @State private var showImporter = false
    /// iPhone: Notizbücher öffnen sich bildschirmfüllend statt im Navigationsstapel.
    /// Dort ist der Stapel in der zusammengeklappten Seitenleiste nicht verlässlich.
    @State private var phoneNotebook: NotebookRoute?
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var isPhoneLayout: Bool { sizeClass == .compact }
    private var isNotebookOpen: Bool { phoneNotebook != nil || !path.isEmpty }

    private func openNotebook(_ id: UUID) {
        if isPhoneLayout {
            phoneNotebook = NotebookRoute(id: id)
        } else {
            path = NavigationPath()
            path.append(NotebookRoute(id: id))
        }
    }

    private func leaveNotebook() {
        model.live.follow(nil) // sonst zöge das Folgen sofort wieder hinein
        phoneNotebook = nil
        path = NavigationPath()
    }
    @Namespace private var zoom

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            LibrarySidebar(
                model: model,
                selection: $selection,
                onNewPlanet: { sheet = .newFolder(parentID: nil) },
                onAccount: { sheet = .account }
            )
        } detail: {
            NavigationStack(path: $path) {
                Group {
                    if selection == .study {
                        StudyHomeView(model: model, onSelect: { selection = $0 })
                    } else if selection == .habits {
                        HabitsView(study: model.study)
                    } else if selection == .planner {
                        PlannerView(study: model.study)
                    } else if selection == .shelf {
                        VitrineView(model: model)
                    } else if selection == .knowledge {
                        KnowledgeMapView(
                            model: model,
                            onOpenNotebook: { openNotebook($0) },
                            onSelectFolder: { selection = .folder($0) })
                    } else {
                        LibraryGrid(
                            model: model,
                            selection: selection ?? .all,
                            zoom: zoom,
                            onSelect: { selection = $0 },
                            onNew: { sheet = $0 },
                            onImport: { showImporter = true },
                            onOpen: { openNotebook($0) }
                        )
                    }
                }
                .navigationDestination(for: NotebookRoute.self) { route in
                    NotebookWorkspace(model: model, notebookID: route.id, onLeave: { leaveNotebook() })
                        .zoomDestination(id: route.id, in: zoom)
                }
            }
        }
        .tint(Esro.indigo)
        .modifier(MissionOverlay(study: model.study))
        .fullScreenCover(isPresented: Binding(
            get: { PauseRequest.shared.isPending && phoneNotebook == nil },
            set: { PauseRequest.shared.isPending = $0 }
        )) {
            PauseView(study: model.study)
        }
        .task {
            let study = model.study
            MissionControl.shared.connect { study.recordMission($0) }
        }
        .fullScreenCover(item: $phoneNotebook) { route in
            NotebookWorkspace(model: model, notebookID: route.id, onLeave: { leaveNotebook() })
                .modifier(MissionOverlay(study: model.study))
                .fullScreenCover(isPresented: Binding(
                    get: { PauseRequest.shared.isPending },
                    set: { PauseRequest.shared.isPending = $0 }
                )) {
                    PauseView(study: model.study)
                }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: ImportableTypes.all, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { importFiles(urls) }
        }
        // „Öffnen in EsroNote“ aus der Dateien-App, Safari oder Mail.
        .onOpenURL { url in
            if PauseRequest.isPauseURL(url) {
                PauseRequest.shared.isPending = true
            } else {
                importFiles([url])
            }
        }
        // Anderes Gerät schreibt: in der Bibliothek zum Mitlesen anbieten.
        .overlay(alignment: .bottom) {
            if !isNotebookOpen, model.live.followedID == nil {
                LiveBanner(model: model)
            }
        }
        .onChange(of: model.live.followedPosition?.notebookID) { _, id in
            guard let id, !isNotebookOpen else { return }
            if model.notebook(id) != nil {
                openNotebook(id)
            } else {
                model.syncNow() // Notizbuch ist noch nicht angekommen
            }
        }
        .overlay {
            if let status = model.importStatus {
                ProgressView(status)
                    .padding(22)
                    .esroGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
        .alert(
            "Import nicht möglich",
            isPresented: Binding(get: { model.importError != nil }, set: { if !$0 { model.setImportError(nil) } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.importError ?? "")
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .newFolder(let parentID):
                NewFolderSheet(model: model, parentID: parentID)
            case .newNotebook(let folderID):
                NewNotebookSheet(model: model, initialFolderID: folderID)
            case .account:
                AccountSheet(session: session, model: model, email: email)
            case .editFolder(let id):
                if let folder = model.folder(id) {
                    NewFolderSheet(model: model, parentID: folder.parentID, editing: folder)
                }
            case .editNotebook(let id):
                if let notebook = model.notebook(id) {
                    EditNotebookSheet(model: model, notebook: notebook)
                }
            }
        }
        .onChange(of: selection) { _, _ in
            path = NavigationPath()
        }
        .onChange(of: path.isEmpty) { _, isEmpty in
            // Beim Schreiben die Seitenleiste ausblenden – volle Fläche für die Seite.
            withAnimation(.easeInOut(duration: 0.3)) {
                columns = isEmpty ? .automatic : .detailOnly
            }
        }
    }
}

// MARK: - Import

extension LibraryShell {
    /// Eine einzelne Datei öffnet sich gleich, mehrere landen in der Bibliothek.
    fileprivate func importFiles(_ urls: [URL]) {
        var folderID: UUID?
        if case .folder(let id) = selection { folderID = id }
        Task {
            guard let notebookID = await model.importDocuments(urls, folderID: folderID), urls.count == 1 else { return }
            openNotebook(notebookID)
        }
    }
}

// MARK: - Seitenleiste

struct LibrarySidebar: View {
    let model: LibraryModel
    @Binding var selection: LibrarySelection?
    let onNewPlanet: () -> Void
    let onAccount: () -> Void

    var body: some View {
        List(selection: $selection) {
            if !model.favoritePlanets.isEmpty {
                Section("Favoriten") {
                    ForEach(model.favoritePlanets) { planet in
                        PlanetRow(folder: planet, count: model.notebookCount(inPlanet: planet.id), isMoon: false)
                            .tag(LibrarySelection.folder(planet.id))
                    }
                }
            }
            Section("Bibliothek") {
                SidebarRow(title: "Alle Notizbücher", systemImage: "books.vertical", count: model.notebooks.count)
                    .tag(LibrarySelection.all)
                SidebarRow(title: "Zuletzt geöffnet", systemImage: "clock", count: nil)
                    .tag(LibrarySelection.recent)
                SidebarRow(title: "PDFs", systemImage: "doc.richtext", count: model.pdfNotebooks.count)
                    .tag(LibrarySelection.pdfs)
            }
            Section("Lernen") {
                SidebarRow(
                    title: "Übersicht",
                    systemImage: "graduationcap",
                    count: model.study.dueCount > 0 ? model.study.dueCount : nil)
                    .tag(LibrarySelection.study)
                SidebarRow(title: "Gewohnheiten", systemImage: "circle.grid.3x3.fill", count: nil)
                    .tag(LibrarySelection.habits)
                SidebarRow(title: "Lernplan", systemImage: "calendar", count: nil)
                    .tag(LibrarySelection.planner)
                SidebarRow(title: "Vitrine", systemImage: "sparkles", count: nil)
                    .tag(LibrarySelection.shelf)
                SidebarRow(title: "Wissenskarte", systemImage: "point.3.connected.trianglepath.dotted", count: nil)
                    .tag(LibrarySelection.knowledge)
            }
            Section("Planeten") {
                ForEach(model.planets) { planet in
                    PlanetRow(folder: planet, count: model.notebookCount(inPlanet: planet.id), isMoon: false)
                        .tag(LibrarySelection.folder(planet.id))
                    ForEach(model.moons(of: planet.id)) { moon in
                        PlanetRow(folder: moon, count: model.notebooks(in: moon.id).count, isMoon: true)
                            .tag(LibrarySelection.folder(moon.id))
                    }
                }
                Button(action: onNewPlanet) {
                    Label("Neuer Planet", systemImage: "plus.circle")
                }
            }
            Section {
                SidebarRow(title: "Papierkorb", systemImage: "trash", count: nil)
                    .tag(LibrarySelection.trash)
            }
        }
        .navigationTitle("EsroNote")
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                Button { model.syncNow() } label: {
                    SyncPill(state: model.syncState)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
                Button(action: onAccount) {
                    Image(systemName: "person.crop.circle")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Konto")
            }
            .padding(12)
            .esroGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }
}

private struct SidebarRow: View {
    let title: String
    let systemImage: String
    let count: Int?

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            if let count {
                Text("\(count)").foregroundStyle(.secondary).font(.subheadline)
            }
        }
    }
}

private struct PlanetRow: View {
    let folder: Folder
    let count: Int
    let isMoon: Bool

    var body: some View {
        HStack(spacing: 10) {
            PlanetView(look: PlanetLook.of(folder), animated: false)
                .frame(width: isMoon ? 18 : 26, height: isMoon ? 18 : 26)
                .frame(width: 28)
            Text(folder.name).lineLimit(1)
            Spacer()
            Text("\(count)").foregroundStyle(.secondary).font(.subheadline)
        }
        .padding(.leading, isMoon ? 16 : 0)
    }
}

/// Sync-Status: kreisender Satellit beim Synchronisieren.
struct SyncPill: View {
    let state: LibraryModel.SyncState

    var body: some View {
        HStack(spacing: 10) {
            OrbitIcon(spinning: state == .syncing, warning: state == .offline)
            VStack(alignment: .leading, spacing: 1) {
                Text(state.title).font(.footnote.weight(.semibold))
                subtitle.font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var subtitle: some View {
        switch state {
        case .idle(let date?):
            Text(date, format: .relative(presentation: .named))
        case .idle(nil):
            Text("bereit")
        case .syncing:
            Text("einen Moment")
        case .offline:
            Text("Änderungen warten")
        }
    }
}
