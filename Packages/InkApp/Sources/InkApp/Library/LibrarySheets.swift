import InkCore
import SwiftUI

/// Neuer Planet (Ordner) oder Mond (Unterordner) – mit Planeten-Auswahl.
struct NewFolderSheet: View {
    let model: LibraryModel
    let parentID: UUID?

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind: PlanetKind = .gas
    @State private var showCustomInfo = false

    private var isMoon: Bool { parentID != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    PlanetView(kind: kind)
                        .frame(width: 150, height: 150)
                        .id(kind)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))

                    TextField(isMoon ? "Name des Mondes" : "Name des Planeten", text: $name)
                        .font(.title3)
                        .padding(14)
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "WÄHLE DEINEN PLANETEN")
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                            ForEach(PlanetKind.allCases) { option in
                                Button {
                                    withAnimation(.spring(response: 0.45, dampingFraction: 0.65)) { kind = option }
                                } label: {
                                    VStack(spacing: 6) {
                                        PlanetView(kind: option, animated: false)
                                            .frame(width: 54, height: 54)
                                        Text(option.name)
                                            .font(.caption)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(
                                        option == kind ? Esro.indigo.opacity(0.15) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                                .buttonStyle(PressableStyle())
                                .foregroundStyle(.primary)
                            }
                            Button { showCustomInfo = true } label: {
                                VStack(spacing: 6) {
                                    Circle()
                                        .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                                        .frame(width: 54, height: 54)
                                        .overlay(Image(systemName: "plus"))
                                    Text("Eigener").font(.caption)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(PressableStyle())
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(24)
            }
            .navigationTitle(isMoon ? "Neuer Mond" : "Neuer Planet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Erstellen") {
                        model.createFolder(name: name, planet: kind, parentID: parentID)
                        dismiss()
                    }
                }
            }
            .alert("Eigene Planeten", isPresented: $showCustomInfo) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Farben, Ringe und Monde selbst gestalten – kommt später.")
            }
        }
    }
}

/// Neues Notizbuch: Titel, Cover, Papier, Planet.
struct NewNotebookSheet: View {
    let model: LibraryModel

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var cover: CoverStyle = .nebula
    @State private var paper: PaperTemplate = .stars
    @State private var folderID: UUID?

    init(model: LibraryModel, initialFolderID: UUID?) {
        self.model = model
        _folderID = State(initialValue: initialFolderID)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .top, spacing: 20) {
                        NotebookCoverView(style: cover, title: title)
                            .frame(width: 110)
                            .id(cover)
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                        VStack(alignment: .leading, spacing: 12) {
                            TextField("Titel", text: $title)
                                .font(.title3)
                                .padding(14)
                                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            Picker("Planet", selection: $folderID) {
                                Text("Kein Planet").tag(UUID?.none)
                                ForEach(model.folderChoices) { item in
                                    Text(item.parentID == nil ? item.name : "   \(item.name)").tag(UUID?.some(item.id))
                                }
                            }
                            .pickerStyle(.menu)
                        }
                    }

                    SectionTitle(text: "COVER")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(CoverStyle.allCases) { option in
                                Button {
                                    withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { cover = option }
                                } label: {
                                    NotebookCoverView(style: option)
                                        .frame(width: 64)
                                        .overlay {
                                            if option == cover {
                                                UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 7, bottomTrailingRadius: 15, topTrailingRadius: 15, style: .continuous)
                                                    .stroke(Esro.indigo, lineWidth: 3)
                                                    .padding(-4)
                                            }
                                        }
                                }
                                .buttonStyle(PressableStyle())
                            }
                        }
                        .padding(8)
                    }

                    SectionTitle(text: "PAPIER")
                    HStack(spacing: 14) {
                        ForEach(PaperTemplate.allCases) { option in
                            Button {
                                withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { paper = option }
                            } label: {
                                VStack(spacing: 8) {
                                    PaperView(template: option)
                                        .aspectRatio(3.0 / 4.0, contentMode: .fit)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(option == paper ? Esro.indigo : Color.secondary.opacity(0.25), lineWidth: option == paper ? 3 : 1)
                                        }
                                    Text(option.name)
                                        .font(.caption)
                                        .foregroundStyle(option == paper ? .primary : .secondary)
                                }
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .padding(24)
            }
            .navigationTitle("Neues Notizbuch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Erstellen") {
                        model.createNotebook(title: title, cover: cover, paper: paper, folderID: folderID)
                        dismiss()
                    }
                }
            }
        }
    }
}

/// Konto, Sync-Status und Entwickler-Tests.
struct AccountSheet: View {
    let session: AppSession
    let model: LibraryModel
    let email: String?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Konto") {
                    LabeledContent("E-Mail", value: email ?? "–")
                    LabeledContent("User-ID") {
                        Text(model.userID.lowercasedString)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
                Section("Synchronisation") {
                    LabeledContent("Status", value: model.syncState.title)
                    if let error = model.lastSyncError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Button("Jetzt synchronisieren") { model.syncNow() }
                }
                Section("Entwickler") {
                    NavigationLink("Canvas-Test") {
                        CanvasSmokeTestView(blobs: session.blobs, userID: model.userID)
                    }
                    NavigationLink("Sync-Test") {
                        SyncTestView(backend: session.backend, userID: model.userID)
                    }
                }
                Section {
                    Button("Abmelden", role: .destructive) {
                        Task { await session.auth.signOut() }
                    }
                }
            }
            .navigationTitle("Konto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }
}
