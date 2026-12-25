import Combine
import InkCore
import PhotosUI
import SwiftUI
import UIKit

/// Rechnet Artefakte im Hintergrund und merkt sie sich. Das Bild eines Artefakts
/// ändert sich nie, also muss es nur einmal berechnet werden.
actor ArtifactImages {
    static let shared = ArtifactImages()

    private var memory: [String: UIImage] = [:]
    private static let width = 360, height = 470

    func image(for artifact: Artifact) -> UIImage? {
        if let cached = memory[artifact.id] { return cached }
        let folder = URL.cachesDirectory.appending(path: "Artifacts")
        let file = folder.appending(path: artifact.id + "-v1.png")
        if let data = try? Data(contentsOf: file), let image = UIImage(data: data) {
            memory[artifact.id] = image
            return image
        }
        let bytes = ArtifactRenderer.render(
            width: Self.width, height: Self.height, palette: artifact.palette, seed: artifact.seed)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cgImage = CGImage(
                width: Self.width, height: Self.height,
                bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Self.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        let image = UIImage(cgImage: cgImage)
        memory[artifact.id] = image
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? image.pngData()?.write(to: file, options: .atomic)
        return image
    }
}

/// Was in der Vitrine stehen kann.
enum ShelfEntry: Identifiable {
    case artifact(Artifact, earned: Bool)
    case figure(Collectible)

    var id: String {
        switch self {
        case .artifact(let artifact, _): "artifact-" + artifact.id
        case .figure(let item): "figure-" + item.id.uuidString
        }
    }

    var isUnlocked: Bool {
        switch self {
        case .artifact(_, let earned): earned
        case .figure(let item): item.isUnlocked
        }
    }

    var title: String {
        switch self {
        case .artifact(let artifact, let earned): earned ? artifact.name : "Noch verborgen"
        case .figure(let item): item.isUnlocked ? item.title : "Noch verborgen"
        }
    }
}

/// Die Vitrine: Hier steht, was man sich erlernt hat.
/// Immer dunkel und von oben beleuchtet, wie ein Schaukasten im Museum.
struct VitrineView: View {
    let model: LibraryModel

    @State private var inspected: ShelfEntry?
    @State private var inspectedCard: Collectible?
    @State private var showAdd = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var study: StudyModel { model.study }
    private static let room = Color(hex: 0x0A090F)

    private var columns: Int { sizeClass == .compact ? 3 : 5 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                header
                shelves(title: "ARTEFAKTE", entries: artifactEntries)
                if !figures.isEmpty {
                    shelves(title: "FIGUREN", entries: figures.map { ShelfEntry.figure($0) })
                }
                cardsSection
            }
            .padding(.vertical, 20)
        }
        .background(Self.room.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .navigationTitle("Vitrine")
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Hinzufügen", systemImage: "plus") { showAdd = true }
            }
        }
        .onAppear { study.unlockEarnedCollectibles() }
        .fullScreenCover(item: $inspected) { entry in
            ArtifactInspector(model: model, entry: entry)
        }
        .fullScreenCover(item: $inspectedCard) { card in
            CardInspector(model: model, card: card)
        }
        .sheet(isPresented: $showAdd) {
            AddCollectibleSheet(model: model)
        }
    }

    private var stats: RewardStats { study.rewardStats }

    private var artifactEntries: [ShelfEntry] {
        let current = stats
        return Artifact.all.map { ShelfEntry.artifact($0, earned: $0.isEarned(by: current)) }
    }

    private var figures: [Collectible] { study.collectibles.filter { $0.kind == .figure } }
    private var cards: [Collectible] { study.collectibles.filter { $0.kind == .card } }

    // MARK: Fortschritt

    private var header: some View {
        let thisWeek = StudyWeeks.daysThisWeek(days: study.learningDays)
        let locked = study.collectibles.filter { !$0.isUnlocked }.count
        return VStack(alignment: .leading, spacing: 10) {
            Text("DIESE WOCHE")
                .font(.caption.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.5))
            HStack(spacing: 8) {
                ForEach(0..<StudyWeeks.goal, id: \.self) { index in
                    Capsule()
                        .fill(index < thisWeek ? Color(hex: 0xFFD766) : Color.white.opacity(0.12))
                        .frame(height: 5)
                }
            }
            Text(weekMessage(days: thisWeek, locked: locked))
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
        }
        .padding(.horizontal, 20)
    }

    private func weekMessage(days: Int, locked: Int) -> String {
        if days >= StudyWeeks.goal {
            return locked > 0 ? "Lernwoche geschafft. Ein neues Stück ist frei." : "Lernwoche geschafft."
        }
        let missing = StudyWeeks.goal - days
        let dayWord = missing == 1 ? "Lerntag" : "Lerntage"
        return locked > 0 ? "Noch \(missing) \(dayWord) bis zum nächsten Stück." : "Noch \(missing) \(dayWord) bis zur Lernwoche."
    }

    // MARK: Regale

    private func shelves(title: String, entries: [ShelfEntry]) -> some View {
        let count = columns
        let rows = stride(from: 0, to: entries.count, by: count).map { start in
            Array(entries[start..<min(start + count, entries.count)])
        }
        return VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.caption.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.5))
                .padding(.horizontal, 20)
            ForEach(rows.indices, id: \.self) { index in
                ShelfRow(model: model, entries: rows[index], columns: count) { entry in
                    inspected = entry
                }
            }
        }
    }

    // MARK: Sammelkarten

    @ViewBuilder
    private var cardsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("SAMMLUNG")
                .font(.caption.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.5))
            if cards.isEmpty {
                Text("Lade schöne Bilder hoch, zum Beispiel Landschaften. Sie bleiben verborgen, und jede Lernwoche deckt eines auf.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.6))
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .compact ? 104 : 160), spacing: 14)], spacing: 14) {
                    ForEach(cards) { card in
                        Button {
                            if card.isUnlocked { inspectedCard = card }
                        } label: {
                            CollectibleCardView(card: card, tilt: .zero)
                        }
                        .buttonStyle(PressableStyle())
                        .contextMenu {
                            Button("Aus der Sammlung entfernen", systemImage: "trash", role: .destructive) {
                                study.delete(card)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
    }
}

/// Ein Glasboden mit Stücken darauf, von oben beleuchtet.
struct ShelfRow: View {
    let model: LibraryModel
    let entries: [ShelfEntry]
    let columns: Int
    let onSelect: (ShelfEntry) -> Void

    private static let reflection: CGFloat = 46
    private static let caption: CGFloat = 34

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(entries) { entry in
                Button {
                    if entry.isUnlocked { onSelect(entry) }
                } label: {
                    ShelfItem(model: model, entry: entry, reflection: Self.reflection, caption: Self.caption)
                }
                .buttonStyle(PressableStyle())
                .frame(maxWidth: .infinity)
            }
            // Leere Plätze, damit ein kurzes Regal nicht auseinandergezogen wird.
            ForEach(entries.count..<max(entries.count, columns), id: \.self) { _ in
                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
            }
        }
        .padding(.horizontal, 8)
        .background(alignment: .bottom) {
            glassShelf
        }
    }

    private var glassShelf: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1)
            LinearGradient(
                colors: [Color(hex: 0x1D1B25), Color(hex: 0x0E0D14), Color(hex: 0x0A090F)],
                startPoint: .top, endPoint: .bottom)
        }
        .frame(height: Self.reflection + Self.caption)
    }
}

/// Ein Stück im Regal, samt Lichtschein und Spiegelung im Glas.
struct ShelfItem: View {
    let model: LibraryModel
    let entry: ShelfEntry
    let reflection: CGFloat
    let caption: CGFloat

    @State private var image: UIImage?

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                // warmer Lichtkegel von oben
                RadialGradient(
                    colors: [Color(red: 1, green: 0.94, blue: 0.86).opacity(entry.isUnlocked ? 0.12 : 0.03), .clear],
                    center: .center, startRadius: 4, endRadius: 130)
                if isLockedArtifact {
                    lockedSilhouette
                } else if let image {
                    figure(image)
                } else {
                    ProgressView().tint(.white.opacity(0.4)).padding(.bottom, 40)
                }
            }
            .aspectRatio(0.78, contentMode: .fit)

            ZStack(alignment: .top) {
                if let image, entry.isUnlocked {
                    // Spiegelung im Glasboden
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(x: 1, y: -1)
                        .padding(.horizontal, 8)
                        .frame(height: reflection, alignment: .top)
                        .blur(radius: 1.5)
                        .opacity(0.3)
                        .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom))
                        .clipped()
                }
            }
            .frame(height: reflection)

            Text(entry.title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.white.opacity(entry.isUnlocked ? 0.8 : 0.35))
                .lineLimit(1)
                .frame(height: caption, alignment: .top)
                .padding(.horizontal, 4)
        }
        .task(id: entry.id) {
            image = await load()
        }
    }

    private var isLockedArtifact: Bool {
        if case .artifact(_, false) = entry { return true }
        return false
    }

    /// Noch nicht verdient: ein dunkler Umriss. Wird nicht gerechnet, das spart viel Zeit.
    private var lockedSilhouette: some View {
        EggShape()
            .fill(Color(hex: 0x15141C))
            .overlay(EggShape().stroke(Color.white.opacity(0.08), lineWidth: 1))
            .overlay {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.22))
            }
            .aspectRatio(360.0 / 470.0, contentMode: .fit)
            .padding(.horizontal, 8)
    }

    /// Verdient: leuchtend. Noch nicht: nur ein dunkler Umriss, der neugierig macht.
    @ViewBuilder
    private func figure(_ image: UIImage) -> some View {
        ZStack(alignment: .bottom) {
            if entry.isUnlocked {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .blur(radius: 20)
                    .opacity(0.7)
                    .blendMode(.plusLighter)
                    .padding(.horizontal, 8)
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(.horizontal, 8)
            } else {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .brightness(-1)
                    .opacity(0.92)
                    .overlay(alignment: .center) {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.25))
                    }
                    .padding(.horizontal, 8)
            }
        }
    }

    private func load() async -> UIImage? {
        switch entry {
        case .artifact(let artifact, let earned):
            return earned ? await ArtifactImages.shared.image(for: artifact) : nil
        case .figure(let item):
            return await model.loadedImage(item.imageID)
        }
    }
}

/// Dieselbe Form wie `ArtifactRenderer`: ein Ei, nach oben schmaler.
struct EggShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = 48
        var right: [CGPoint] = []
        for step in 0...steps {
            let yy = -1 + 2 * Double(step) / Double(steps)
            let width = 0.88 * max(0, 1 - yy * yy).squareRoot() * (1 + 0.16 * yy)
            right.append(CGPoint(x: width, y: yy * 0.96))
        }
        func place(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: rect.midX + x * rect.width / 2, y: rect.midY + y * rect.height / 2)
        }
        path.move(to: place(right[0].x, right[0].y))
        for point in right.dropFirst() { path.addLine(to: place(point.x, point.y)) }
        for point in right.reversed() { path.addLine(to: place(-point.x, point.y)) }
        path.closeSubpath()
        return path
    }
}

/// Sammelkarte: randloses Foto, hauchfeine Goldkante und ein Glanz, der dem Licht folgt.
struct CollectibleCardView: View {
    let card: Collectible
    /// Neigung von -1 bis 1. Bewegt den Glanz.
    let tilt: CGSize

    /// Wird hochgezählt, wenn ein Bild aus der Cloud ankommt.
    @State private var imageTick = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            Color(hex: 0x15141C)
            if let image = PageImages.shared.image(card.imageID) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .clipped()
                    .blur(radius: card.isUnlocked ? 0 : 22)
                    .saturation(card.isUnlocked ? 1.05 : 0.25)
                    .brightness(card.isUnlocked ? 0 : -0.32)
            }
            if card.isUnlocked {
                LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .center, endPoint: .bottom)
                // Glanz
                LinearGradient(
                    colors: [.clear, .white.opacity(0.3), Color(hex: 0xFFD766).opacity(0.16), .clear],
                    startPoint: UnitPoint(x: 0.05 + tilt.width * 0.5, y: 0.05 + tilt.height * 0.5),
                    endPoint: UnitPoint(x: 0.95 + tilt.width * 0.5, y: 0.95 + tilt.height * 0.5))
                    .blendMode(.softLight)
                Text(card.title)
                    .font(.system(.footnote, design: .serif, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .padding(12)
            } else {
                Image(systemName: "lock.fill")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .aspectRatio(0.68, contentMode: .fit)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: card.isUnlocked
                        ? [Color(hex: 0xFFE9B0).opacity(0.9), Color(hex: 0x9B7B3A).opacity(0.5), Color(hex: 0xFFE9B0).opacity(0.7)]
                        : [Color.white.opacity(0.12), Color.white.opacity(0.05)],
                    startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.55), radius: 14, y: 10)
        .id(imageTick)
        .onReceive(NotificationCenter.default.publisher(for: .pageImageArrived)) { _ in
            imageTick += 1
        }
    }
}

// MARK: - Ansehen

/// Zum Anfassen: Mit dem Finger kippen, das Stück folgt, der Glanz wandert mit.
struct TiltModifier: ViewModifier {
    @Binding var tilt: CGSize

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(Double(tilt.width) * 16), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .rotation3DEffect(.degrees(Double(-tilt.height) * 12), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        tilt = CGSize(
                            width: max(-1, min(1, value.translation.width / 160)),
                            height: max(-1, min(1, value.translation.height / 160)))
                    }
                    .onEnded { _ in
                        withAnimation(.spring(response: 0.6, dampingFraction: 0.55)) { tilt = .zero }
                    })
    }
}

struct ArtifactInspector: View {
    let model: LibraryModel
    let entry: ShelfEntry

    @State private var image: UIImage?
    @State private var tilt = CGSize.zero
    @State private var shareImage: UIImage?
    @Environment(\.dismiss) private var dismiss

    private var subtitle: String {
        switch entry {
        case .artifact(let artifact, _): artifact.requirement
        case .figure: "Durch Lernwochen freigeschaltet"
        }
    }

    var body: some View {
        InspectorFrame(title: entry.title, subtitle: subtitle, shareImage: shareImage) {
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .blur(radius: 50)
                        .opacity(0.75)
                        .blendMode(.plusLighter)
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .modifier(TiltModifier(tilt: $tilt))
                } else {
                    ProgressView().tint(.white)
                }
            }
            .padding(40)
        }
        .task {
            switch entry {
            case .artifact(let artifact, _):
                image = await ArtifactImages.shared.image(for: artifact)
            case .figure(let item):
                image = await model.loadedImage(item.imageID)
            }
            if let image {
                shareImage = ShareCard.render(image: image, title: entry.title, subtitle: subtitle)
            }
        }
    }
}

struct CardInspector: View {
    let model: LibraryModel
    let card: Collectible

    @State private var tilt = CGSize.zero
    @State private var shareImage: UIImage?

    var body: some View {
        InspectorFrame(title: card.title, subtitle: "Aus deiner Sammlung", shareImage: shareImage) {
            CollectibleCardView(card: card, tilt: tilt)
                .modifier(TiltModifier(tilt: $tilt))
                .padding(28)
                .frame(maxWidth: 520)
        }
        .task {
            if let image = await model.loadedImage(card.imageID) {
                shareImage = ShareCard.render(image: image, title: card.title, subtitle: "Aus meiner Sammlung")
            }
        }
    }
}

struct InspectorFrame<Content: View>: View {
    let title: String
    let subtitle: String
    let shareImage: UIImage?
    @ViewBuilder let content: () -> Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color(hex: 0x08070C).ignoresSafeArea()
            RadialGradient(
                colors: [Color(red: 1, green: 0.94, blue: 0.86).opacity(0.1), .clear],
                center: .top, startRadius: 10, endRadius: 520)
                .ignoresSafeArea()
            VStack(spacing: 16) {
                HStack {
                    Button("Schließen", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                        .font(.title3)
                    Spacer()
                    if let shareImage {
                        let preview = Image(uiImage: shareImage)
                        ShareLink(item: preview, preview: SharePreview(title, image: preview)) {
                            Label("Teilen", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                .padding(.horizontal, 20)
                .foregroundStyle(.white)
                content()
                    .frame(maxHeight: .infinity)
                VStack(spacing: 4) {
                    Text(title)
                        .font(.system(.title2, design: .serif, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.6))
                }
                .padding(.bottom, 24)
            }
            .padding(.top, 12)
        }
        .environment(\.colorScheme, .dark)
    }
}

/// Ein Bild zum Herzeigen.
@MainActor
enum ShareCard {
    static func render(image: UIImage, title: String, subtitle: String) -> UIImage? {
        let view = ZStack {
            Color(hex: 0x08070C)
            RadialGradient(
                colors: [Color(red: 1, green: 0.94, blue: 0.86).opacity(0.12), .clear],
                center: .top, startRadius: 10, endRadius: 620)
            VStack(spacing: 26) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 780)
                VStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 38, weight: .semibold, design: .serif))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(60)
        }
        .frame(width: 1080, height: 1350)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        return renderer.uiImage
    }
}

// MARK: - Hinzufügen

/// Eigene Bilder einmal hochladen. Danach müssen sie durch Lernwochen erspielt werden.
struct AddCollectibleSheet: View {
    let model: LibraryModel

    @State private var kind = Collectible.Kind.card
    @State private var title = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var cardData: Data?
    @State private var cutout: CutoutSource?
    @State private var figureData: Data?
    @State private var isSaving = false
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    private var chosenData: Data? { kind == .card ? cardData : figureData }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Art", selection: $kind) {
                        Text("Sammelkarte").tag(Collectible.Kind.card)
                        Text("Figur").tag(Collectible.Kind.figure)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(kind == .card
                        ? "Karten zeigen das ganze Bild, ideal für Landschaften. Hochformat wirkt am besten."
                        : "Figuren werden freigestellt und stehen im Regal, zum Beispiel ein Teddy. Ein schlichter Hintergrund gelingt am besten.")
                }
                Section {
                    TextField("Name", text: $title)
                    Button(chosenData == nil ? "Bild auswählen" : "Anderes Bild", systemImage: "photo") {
                        showPhotos = true
                    }
                }
                if let chosenData, let image = UIImage(data: chosenData) {
                    Section("Vorschau") {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 260)
                            .frame(maxWidth: .infinity)
                    }
                }
                if failed {
                    Text("Das Bild konnte nicht gespeichert werden.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Neues Sammelstück")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        Task { await save() }
                    }
                    .disabled(chosenData == nil || isSaving)
                }
            }
            .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                Task { await load(item) }
            }
            .sheet(item: $cutout) { source in
                StickerCutoutSheet(source: source) { data in
                    figureData = data
                }
            }
        }
    }

    private func load(_ item: PhotosPickerItem) async {
        failed = false
        guard let raw = try? await item.loadTransferable(type: Data.self) else {
            failed = true
            return
        }
        if kind == .card {
            let prepared = await Task.detached(priority: .userInitiated) { ImageCutout.preparedPhoto(raw) }.value
            cardData = prepared?.data
            failed = prepared == nil
        } else {
            let prepared = await Task.detached(priority: .userInitiated) { ImageCutout.preparedSticker(raw) }.value
            if let prepared {
                cutout = CutoutSource(data: prepared)
            } else {
                failed = true
            }
        }
    }

    private func save() async {
        guard let data = chosenData else { return }
        isSaving = true
        defer { isSaving = false }
        guard let id = await model.addImage(data) else {
            failed = true
            return
        }
        model.study.addCollectible(kind: kind, title: title, imageID: id)
        dismiss()
    }
}
