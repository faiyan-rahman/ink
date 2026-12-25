import InkCore
import PhotosUI
import SwiftUI

/// Planet (Ordner) oder Mond (Unterordner) anlegen oder bearbeiten.
struct NewFolderSheet: View {
    let model: LibraryModel
    let parentID: UUID?
    var editing: Folder?

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var look: PlanetLook

    init(model: LibraryModel, parentID: UUID?, editing: Folder? = nil) {
        self.model = model
        self.parentID = parentID
        self.editing = editing
        _name = State(initialValue: editing?.name ?? "")
        _look = State(initialValue: editing.map(PlanetLook.of) ?? PlanetLook(kind: .gas))
    }

    private var isMoon: Bool { parentID != nil }

    private var screenTitle: String {
        if editing != nil { return isMoon ? "Mond bearbeiten" : "Planet bearbeiten" }
        return isMoon ? "Neuer Mond" : "Neuer Planet"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    PlanetView(look: look)
                        .frame(width: 150, height: 150)
                        .id(look)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))

                    TextField(isMoon ? "Name des Mondes" : "Name des Planeten", text: $name)
                        .font(.title3)
                        .padding(14)
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "WÄHLE DEINEN PLANETEN")
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                            ForEach(PlanetKind.allCases) { option in
                                presetButton(option)
                            }
                            customButton
                        }
                    }

                    if look.isCustom {
                        customControls
                    }
                }
                .padding(24)
            }
            .navigationTitle(screenTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing == nil ? "Erstellen" : "Sichern") {
                        if let editing {
                            model.updateFolder(editing, name: name, planet: look)
                        } else {
                            model.createFolder(name: name, planet: look, parentID: parentID)
                        }
                        dismiss()
                    }
                }
            }
        }
    }

    private func presetButton(_ option: PlanetKind) -> some View {
        let selected = !look.isCustom && look.kind == option
        return Button {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.65)) { look = PlanetLook(kind: option) }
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
            .background(selected ? Esro.indigo.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(.primary)
    }

    private var customButton: some View {
        Button {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.65)) {
                look = PlanetLook(kind: look.kind, color: look.color ?? 0x3F6FB6, ring: look.ring ?? look.hasRing)
            }
        } label: {
            VStack(spacing: 6) {
                Circle()
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .frame(width: 54, height: 54)
                    .overlay(Image(systemName: "paintpalette"))
                Text("Eigener").font(.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(look.isCustom ? Esro.indigo.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(.secondary)
    }

    /// Eigener Planet: Farbe, Oberfläche und Ring.
    private var customControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: "DEIN PLANET")
            ColorPicker("Farbe", selection: colorBinding, supportsOpacity: false)
            HStack {
                Text("Oberfläche")
                Spacer()
                Picker("Oberfläche", selection: surfaceBinding) {
                    ForEach(PlanetKind.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.menu)
            }
            Toggle("Ring", isOn: ringBinding).tint(Esro.indigo)
        }
        .padding(16)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(hex: look.color ?? 0x3F6FB6) },
            set: { new in look.color = InkColor(new).rgba >> 8 })
    }

    private var surfaceBinding: Binding<PlanetKind> {
        Binding(get: { look.kind }, set: { look.kind = $0 })
    }

    private var ringBinding: Binding<Bool> {
        Binding(get: { look.hasRing }, set: { look.ring = $0 })
    }
}

/// Eigenes Foto oder ein Entwurf: die Auswahl für neue und vorhandene Notizbücher.
struct CoverPicker: View {
    let model: LibraryModel
    let title: String
    @Binding var cover: CoverStyle
    @Binding var photoID: UUID?

    @State private var photoItem: PhotosPickerItem?
    @State private var isLoadingPhoto = false
    @State private var photoFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(text: "EIGENES FOTO")
                HStack(spacing: 16) {
                    if photoID != nil {
                        NotebookCoverView(style: cover, title: title, depth: true, photoID: photoID)
                            .frame(width: 86)
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(photoID == nil ? "Foto auswählen" : "Anderes Foto", systemImage: "photo")
                    }
                    .buttonStyle(.bordered)
                    if isLoadingPhoto { ProgressView() }
                    if photoFailed {
                        Text("Das Foto konnte nicht geladen werden.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                Task { await loadPhoto(item) }
            }

            ForEach(CoverStyle.Series.allCases) { series in
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: series.displayName.uppercased())
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 20) {
                            ForEach(CoverStyle.allCases.filter { $0.series == series }) { option in
                                coverButton(option)
                            }
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 4)
                    }
                }
            }
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        isLoadingPhoto = true
        photoFailed = false
        defer { isLoadingPhoto = false }
        guard let raw = try? await item.loadTransferable(type: Data.self) else {
            photoFailed = true
            return
        }
        let prepared = await Task.detached(priority: .userInitiated) { ImageCutout.preparedPhoto(raw) }.value
        guard let prepared, let id = await model.addImage(prepared.data) else {
            photoFailed = true
            return
        }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { photoID = id }
    }

    private func coverButton(_ option: CoverStyle) -> some View {
        let selected = photoID == nil && option == cover
        return Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                cover = option
                photoID = nil
            }
        } label: {
            VStack(spacing: 8) {
                NotebookCoverView(style: option, title: title, depth: true)
                    .frame(width: 86)
                    .scaleEffect(selected ? 1.05 : 1)
                HStack(spacing: 4) {
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Esro.indigo) }
                    Text(option.displayName)
                }
                .font(.caption)
                .foregroundStyle(selected ? .primary : .secondary)
            }
        }
        .buttonStyle(PressableStyle())
    }
}

/// Titel und Cover eines vorhandenen Notizbuchs ändern.
struct EditNotebookSheet: View {
    let model: LibraryModel
    let notebook: Notebook

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var cover: CoverStyle
    @State private var photoID: UUID?

    init(model: LibraryModel, notebook: Notebook) {
        self.model = model
        self.notebook = notebook
        _title = State(initialValue: notebook.title)
        _cover = State(initialValue: CoverStyle.of(notebook))
        _photoID = State(initialValue: notebook.coverPhotoID)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    TextField("Titel des Notizbuchs", text: $title)
                        .font(.title2.weight(.semibold))
                        .padding(14)
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    if model.pdfNotebookIDs.contains(notebook.id) {
                        Text("PDF-Notizbücher zeigen ihre erste Seite als Cover.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        CoverPicker(model: model, title: title, cover: $cover, photoID: $photoID)
                    }
                }
                .padding(24)
            }
            .navigationTitle("Titel und Cover")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        let value = photoID.map(Notebook.coverValue(photoID:)) ?? cover.rawValue
                        model.updateNotebook(notebook, title: title, coverValue: value)
                        dismiss()
                    }
                }
            }
        }
    }
}

/// Neues Notizbuch: oben Titel und alle Einstellungen, darunter die Cover.
struct NewNotebookSheet: View {
    let model: LibraryModel

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var cover: CoverStyle = .sky
    @State private var photoID: UUID?
    @State private var paper = PaperSpec.default
    @State private var folderID: UUID?
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(model: LibraryModel, initialFolderID: UUID?) {
        self.model = model
        _folderID = State(initialValue: initialFolderID)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    TextField("Titel des Notizbuchs", text: $title)
                        .font(.title2.weight(.semibold))
                        .padding(14)
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    settings

                    CoverPicker(model: model, title: title, cover: $cover, photoID: $photoID)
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
                        let value = photoID.map(Notebook.coverValue(photoID:)) ?? cover.rawValue
                        model.createNotebook(title: title, coverValue: value, paper: paper, folderID: folderID)
                        dismiss()
                    }
                }
            }
        }
    }

    /// Vorschau links, alle Einstellungen rechts – direkt unter dem Titel.
    private var settings: some View {
        // Auf dem iPhone ist nebeneinander kein Platz.
        let layout = sizeClass == .compact
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 26))
        return layout {
            VStack(spacing: 14) {
                NotebookCoverView(style: cover, title: title, depth: true, photoID: photoID)
                    .frame(width: 128)
                    .id(cover)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                PaperView(spec: paper)
                    .frame(width: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            }
            .frame(width: 150)

            VStack(alignment: .leading, spacing: 14) {
                option("Planet") {
                    Picker("Planet", selection: $folderID) {
                        Text("Kein Planet").tag(UUID?.none)
                        ForEach(model.folderChoices) { item in
                            Text(item.parentID == nil ? item.name : "   \(item.name)").tag(UUID?.some(item.id))
                        }
                    }
                    .pickerStyle(.menu)
                }
                option("Format") {
                    HStack(spacing: 10) {
                        Picker("Format", selection: $paper.format) {
                            ForEach(PageFormat.allCases, id: \.self) { format in
                                Text(format.displayName).tag(format)
                            }
                        }
                        .pickerStyle(.menu)
                        Picker("Ausrichtung", selection: $paper.landscape) {
                            Image(systemName: "rectangle.portrait").tag(false)
                            Image(systemName: "rectangle").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 110)
                        .disabled(!paper.format.allowsLandscape)
                    }
                }
                option("Papier") {
                    HStack(spacing: 8) {
                        ForEach(PaperPattern.allCases, id: \.self) { pattern in
                            chip(pattern.displayName, selected: paper.pattern == pattern) {
                                paper.pattern = pattern
                            }
                        }
                    }
                }
                option("Farbe") {
                    HStack(spacing: 10) {
                        ForEach(PaperColor.allCases, id: \.self) { color in
                            let selected = paper.color == color
                            Button {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { paper.color = color }
                            } label: {
                                Circle()
                                    .fill(InkColor(rgba: color.rgba).swiftUIColor)
                                    .frame(width: 26, height: 26)
                                    .overlay(Circle().stroke(Color.black.opacity(0.15), lineWidth: 1))
                                    .padding(3)
                                    .overlay(Circle().stroke(selected ? Esro.indigo : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(color.displayName)
                        }
                    }
                }
                Text(formatHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func option<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            content()
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { action() }
        } label: {
            Text(title)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(selected ? Esro.indigo.opacity(0.16) : Color.secondary.opacity(0.1), in: Capsule())
                .foregroundStyle(selected ? Esro.indigo : .primary)
        }
        .buttonStyle(.plain)
    }

    /// z. B. "A4 · 210 × 297 mm – lässt sich 1:1 drucken"
    private var formatHint: String {
        let size = paper.pageSize
        let mm = PenSettings.pointsPerMillimeter
        let w = Int((size.width / mm).rounded()), h = Int((size.height / mm).rounded())
        return "\(paper.format.displayName) · \(w) × \(h) mm – lässt sich 1:1 drucken"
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
                Section("Handschrift-Backup") {
                    LabeledContent("Gesicherte Seiten", value: "\(model.backupSafePages)")
                    if model.backupWaitingPages > 0 {
                        LabeledContent("Warten auf Sicherung", value: "\(model.backupWaitingPages)")
                    }
                    if let date = model.lastBackupDate {
                        LabeledContent("Zuletzt vollständig", value: date.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let error = model.lastBackupError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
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
