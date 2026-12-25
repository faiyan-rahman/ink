import InkCore
import PhotosUI
import SwiftUI
import UIKit

/// Das Zeichenfenster einer Kartenseite: Finger und Pencil zeichnen direkt los.
@MainActor
@Observable
final class CardDrawingPad {
    private(set) var canUndo = false
    private(set) var hasInk = false
    private(set) var color = InkColor.ink
    private(set) var isErasing = false

    @ObservationIgnored private weak var canvas: InkCanvasView?

    func attach(_ canvas: InkCanvasView) {
        self.canvas = canvas
        canvas.paper = nil
        canvas.allowsFingerDrawing = true
        canvas.recognizesShapes = false
        canvas.penSettings = PenSettings.defaults(for: .ballpoint)
        canvas.eraserRadius = 14
        apply(to: canvas)
        canvas.onChange = { [weak self] document in
            self?.hasInk = !document.strokes.isEmpty
            self?.canUndo = document.canUndo
        }
    }

    private func apply(to canvas: InkCanvasView) {
        canvas.penColor = color
        canvas.tool = isErasing ? .eraser(partial: false) : .pen(.ballpoint)
    }

    func selectColor(_ new: InkColor) {
        color = new
        isErasing = false
        if let canvas { apply(to: canvas) }
    }

    func selectEraser() {
        isErasing = true
        if let canvas { apply(to: canvas) }
    }

    func undo() { canvas?.undo() }

    func clear() {
        canvas?.load(PageContent())
        hasInk = false
        canUndo = false
    }

    /// Die Zeichnung, gegebenenfalls über einem Bild, als fertige Bilddatei.
    func render(over background: UIImage?) -> Data? {
        canvas?.drawingImage(over: background)
    }
}

struct CardDrawingCanvas: UIViewRepresentable {
    let pad: CardDrawingPad

    func makeUIView(context: Context) -> InkCanvasView {
        let canvas = InkCanvasView(frame: .zero)
        canvas.contentMode = .redraw // Größe ändert sich: neu zeichnen statt verzerren
        pad.attach(canvas)
        return canvas
    }

    func updateUIView(_ canvas: InkCanvasView, context: Context) {}
}

/// Eine Seite der Karte im Entwurf: Text, Zeichnung und Bild in beliebiger Mischung.
@MainActor
@Observable
final class CardSideDraft {
    var text: String
    var showsText: Bool
    var showsDrawing = false
    /// Vorhandenes oder neu gewähltes Bild. Die Zeichnung liegt darüber.
    var background: UIImage?
    /// Bild der Karte, solange sich nichts geändert hat.
    let existingImageID: UUID?
    var backgroundChanged = false
    let pad = CardDrawingPad()

    init(text: String, imageID: UUID?) {
        self.text = text
        existingImageID = imageID
        background = imageID.flatMap { PageImages.shared.image($0) }
        showsText = imageID == nil || !text.isEmpty
    }

    var trimmedText: String {
        showsText ? text.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    var hasContent: Bool {
        !trimmedText.isEmpty || background != nil || pad.hasInk
    }

    /// Das fertige Bild dieser Seite: `nil` = kein Bild.
    func finishedImage(model: LibraryModel) async -> UUID? {
        if pad.hasInk {
            guard let data = pad.render(over: background) else { return existingImageID }
            return await model.addImage(data)
        }
        guard backgroundChanged else { return background == nil ? nil : existingImageID }
        guard let background, let data = background.jpegData(compressionQuality: 0.85) else { return nil }
        return await model.addImage(data)
    }
}

/// Karte anlegen oder ändern: Die Karte selbst ist das Formular.
/// Oben umdrehen, unten wählen, was auf diese Seite soll.
struct CardEditorSheet: View {
    let model: LibraryModel
    let deckID: UUID
    let card: Card?

    @State private var front: CardSideDraft
    @State private var back: CardSideDraft
    @State private var showingBack = false
    @State private var isSaving = false
    @State private var saveFailed = false
    @Environment(\.dismiss) private var dismiss

    init(model: LibraryModel, deckID: UUID, card: Card?) {
        self.model = model
        self.deckID = deckID
        self.card = card
        _front = State(initialValue: CardSideDraft(text: card?.frontText ?? "", imageID: card?.frontImageID))
        _back = State(initialValue: CardSideDraft(text: card?.backText ?? "", imageID: card?.backImageID))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Picker("Seite", selection: $showingBack) {
                    Text("Vorderseite").tag(false)
                    Text("Rückseite").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)

                // Beide Seiten bleiben aufgebaut, sonst ginge die Zeichnung beim Umdrehen verloren.
                ZStack {
                    CardSideEditor(draft: front, label: "FRAGE", accent: DeckStyle.look(deckID).glow)
                        .opacity(showingBack ? 0 : 1)
                        .allowsHitTesting(!showingBack)
                    CardSideEditor(draft: back, label: "ANTWORT", accent: DeckStyle.look(deckID).glow)
                        .opacity(showingBack ? 1 : 0)
                        .allowsHitTesting(showingBack)
                }

                if saveFailed {
                    Text("Die Karte konnte nicht gespeichert werden.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(card == nil ? "Neue Karte" : "Karte bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        Task { await save() }
                    }
                    .disabled(!front.hasContent || isSaving)
                }
            }
        }
        // Beim Zeichnen darf das Fenster nicht nach unten wegrutschen.
        .interactiveDismissDisabled()
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let frontImage = await front.finishedImage(model: model)
        let backImage = await back.finishedImage(model: model)
        if frontImage == nil, front.pad.hasInk || (front.backgroundChanged && front.background != nil) {
            saveFailed = true
            return
        }
        if let card {
            model.study.update(
                card, frontText: front.trimmedText, backText: back.trimmedText,
                frontImageID: frontImage, backImageID: backImage)
        } else {
            model.study.createCard(
                deckID: deckID, frontText: front.trimmedText, backText: back.trimmedText,
                frontImageID: frontImage, backImageID: backImage)
        }
        dismiss()
    }
}

/// Eine Seite im Entwurf.
struct CardSideEditor: View {
    let draft: CardSideDraft
    let label: String
    let accent: Color

    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotos = false
    @FocusState private var textFocused: Bool

    private var showsWindow: Bool { draft.showsDrawing || draft.background != nil || draft.pad.hasInk }

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 12) {
                HStack {
                    CardLabel(text: label, accent: accent)
                    Spacer()
                }
                // Das Fenster bleibt aufgebaut, damit beim Ausblenden nichts verloren geht.
                drawingWindow
                    .frame(maxHeight: showsWindow ? .infinity : 0)
                    .opacity(showsWindow ? 1 : 0)
                    .allowsHitTesting(draft.showsDrawing)
                if draft.showsText {
                    TextField(label == "FRAGE" ? "Frage eingeben" : "Antwort eingeben", text: textBinding, axis: .vertical)
                        .font(showsWindow ? .title3 : .system(.title, design: .rounded, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.black.opacity(0.85))
                        .focused($textFocused)
                        .lineLimit(1...6)
                        .frame(maxHeight: showsWindow ? nil : CGFloat.infinity)
                }
                if !showsWindow, !draft.showsText {
                    Text("Wähle unten, was auf diese Seite soll.")
                        .foregroundStyle(Color.black.opacity(0.45))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(CardSurface(accent: accent))

            if draft.showsDrawing {
                drawingTools
            }
            contentChips
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await loadPhoto(item) }
        }
    }

    private var textBinding: Binding<String> {
        Binding(get: { draft.text }, set: { draft.text = $0 })
    }

    private var drawingWindow: some View {
        ZStack {
            if let background = draft.background {
                Image(uiImage: background)
                    .resizable()
                    .scaledToFit()
            }
            CardDrawingCanvas(pad: draft.pad)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if draft.showsDrawing {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(accent.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// Was auf diese Seite soll. Alles lässt sich frei kombinieren.
    private var contentChips: some View {
        HStack(spacing: 8) {
            chip("Text", systemImage: "textformat", isOn: draft.showsText) {
                draft.showsText.toggle()
                textFocused = draft.showsText
            }
            chip("Zeichnen", systemImage: "pencil.tip", isOn: draft.showsDrawing) {
                draft.showsDrawing.toggle()
                textFocused = false
            }
            chip(draft.background == nil ? "Bild" : "Anderes Bild", systemImage: "photo", isOn: draft.background != nil) {
                showPhotos = true
            }
            if draft.background != nil {
                Button {
                    draft.background = nil
                    draft.backgroundChanged = true
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bild entfernen")
            }
        }
    }

    private var drawingTools: some View {
        HStack(spacing: 8) {
            ForEach(InkEditorModel.palette(for: .ballpoint), id: \.self) { color in
                let selected = !draft.pad.isErasing && draft.pad.color == color
                Button {
                    draft.pad.selectColor(color)
                } label: {
                    Circle()
                        .fill(color.swiftUIColor)
                        .frame(width: 24, height: 24)
                        .padding(3)
                        .overlay(Circle().stroke(selected ? color.swiftUIColor : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
            }
            Divider().frame(height: 24)
            toolButton("Radierer", systemImage: "eraser", isOn: draft.pad.isErasing) { draft.pad.selectEraser() }
            toolButton("Rückgängig", systemImage: "arrow.uturn.backward", isOn: false) { draft.pad.undo() }
                .disabled(!draft.pad.canUndo)
            toolButton("Alles löschen", systemImage: "trash", isOn: false) { draft.pad.clear() }
                .disabled(!draft.pad.hasInk)
        }
    }

    private func toolButton(_ title: String, systemImage: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: 36, height: 36)
                .background(isOn ? Esro.indigo.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(isOn ? Esro.indigo : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func chip(_ title: String, systemImage: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            chipLabel(title, systemImage: systemImage, isOn: isOn)
        }
        .buttonStyle(.plain)
    }

    private func chipLabel(_ title: String, systemImage: String, isOn: Bool) -> some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(isOn ? Esro.indigo.opacity(0.16) : Color.secondary.opacity(0.12), in: Capsule())
            .foregroundStyle(isOn ? Esro.indigo : Color.primary)
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        guard let raw = try? await item.loadTransferable(type: Data.self) else { return }
        let prepared = await Task.detached(priority: .userInitiated) { ImageCutout.preparedPhoto(raw) }.value
        guard let prepared, let image = UIImage(data: prepared.data) else { return }
        draft.background = image
        draft.backgroundChanged = true
    }
}

/// Die Oberfläche jeder Karte: helles Papier, damit Handschrift immer lesbar bleibt,
/// mit einem Leuchten in der Farbe des Stapels.
struct CardSurface: View {
    let accent: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        ZStack {
            shape.fill(Esro.paper)
            shape.fill(
                RadialGradient(
                    colors: [accent.opacity(0.2), .clear],
                    center: .topTrailing, startRadius: 0, endRadius: 420))
            shape.strokeBorder(
                LinearGradient(colors: [accent.opacity(0.8), accent.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 1.5)
        }
        .shadow(color: accent.opacity(0.28), radius: 22, y: 10)
    }
}

struct CardLabel: View {
    let text: String
    let accent: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(1.2)
            .foregroundStyle(Color.black.opacity(0.55))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(accent.opacity(0.22), in: Capsule())
    }
}

/// Jeder Stapel hat einen festen Planeten, der ihm Farbe und Gesicht gibt.
enum DeckStyle {
    static func look(_ deckID: UUID) -> PlanetLook {
        PlanetLook(kind: PlanetKind.allCases[Int(deckID.uuid.0) % PlanetKind.allCases.count])
    }
}

/// Eine Kartenseite zum Ansehen. Passt sich dem Inhalt an: nur Text wird groß und
/// mittig, nur ein Bild füllt die Karte, beides steht übereinander.
struct CardFaceView: View {
    let text: String
    let imageID: UUID?
    var compact = false

    var body: some View {
        if compact {
            HStack(spacing: 10) {
                image(maxHeight: 44)
                if !text.isEmpty {
                    Text(text).font(.subheadline).lineLimit(2)
                } else if imageID == nil {
                    Text("Leer").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        } else if imageID == nil {
            Text(text)
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.4)
                .foregroundStyle(Color.black.opacity(0.85))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 14) {
                image(maxHeight: .infinity)
                if !text.isEmpty {
                    Text(text)
                        .font(.system(.title3, design: .rounded, weight: .medium))
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(Color.black.opacity(0.85))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func image(maxHeight: CGFloat) -> some View {
        if let imageID {
            if let image = PageImages.shared.image(imageID) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: maxHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                ProgressView()
                    .frame(maxWidth: compact ? CGFloat(44) : CGFloat.infinity, maxHeight: maxHeight)
            }
        }
    }
}

/// Die Karte beim Lernen: dreht sich wie eine echte Karte um.
struct FlipCardView: View {
    let card: Card
    let isFlipped: Bool

    var body: some View {
        let accent = DeckStyle.look(card.deckID).glow
        ZStack {
            side(label: "FRAGE", text: card.frontText, imageID: card.frontImageID, accent: accent)
                .opacity(isFlipped ? 0 : 1)
            side(label: "ANTWORT", text: card.backText, imageID: card.backImageID, accent: accent)
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                .opacity(isFlipped ? 1 : 0)
        }
        .rotation3DEffect(.degrees(isFlipped ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
    }

    private func side(label: String, text: String, imageID: UUID?, accent: Color) -> some View {
        VStack(spacing: 10) {
            HStack {
                CardLabel(text: label, accent: accent)
                Spacer()
                PlanetView(look: DeckStyle.look(card.deckID), animated: false)
                    .frame(width: 30, height: 30)
            }
            if text.isEmpty, imageID == nil {
                Text("Auf dieser Seite steht nichts.")
                    .foregroundStyle(Color.black.opacity(0.45))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                CardFaceView(text: text, imageID: imageID)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(CardSurface(accent: accent))
    }
}
