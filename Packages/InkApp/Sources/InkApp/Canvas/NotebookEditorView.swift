import InkCore
import SwiftUI
import UIKit

/// Zustand des Editors: Werkzeug, Farben, Einstellungen pro Stift, Speichern.
/// Stift-Einstellungen und Farben merkt sich die App (UserDefaults).
/// Vorerst eine Seite pro Notizbuch, lokal gespeichert.
@MainActor
@Observable
final class InkEditorModel {
    private(set) var tool: CanvasTool = .pen(.ballpoint)
    private(set) var lastPen: PenKind = .ballpoint
    private(set) var lastEraserPartial = false
    private(set) var penColors: [PenKind: InkColor] = [
        .ballpoint: .ink, .fountain: .blue, .pencil: .ink, .highlighter: .highlightYellow,
    ]
    private(set) var penSettings: [PenKind: PenSettings] = Dictionary(
        uniqueKeysWithValues: PenKind.allCases.map { ($0, PenSettings.defaults(for: $0)) })
    private(set) var eraserMillimeters: Double = 3.5
    private(set) var fingerDrawing = false
    private(set) var canUndo = false
    private(set) var canRedo = false

    @ObservationIgnored private weak var canvas: InkCanvasView?
    @ObservationIgnored private var fileURL: URL?
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var pendingStrokes: [Stroke]?
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init() {
        restorePreferences()
    }

    var color: InkColor { penColors[lastPen] ?? .ink }

    var settings: PenSettings { penSettings[lastPen] ?? .defaults(for: lastPen) }

    var isPen: Bool {
        if case .pen = tool { return true }
        return false
    }

    var isEraser: Bool {
        if case .eraser = tool { return true }
        return false
    }

    static func palette(for pen: PenKind) -> [InkColor] {
        if pen == .highlighter {
            return [.highlightYellow, InkColor(rgba: 0x9BE89BFF), InkColor(rgba: 0xFFB3C7FF),
                    InkColor(rgba: 0x9CCBFFFF), InkColor(rgba: 0xFFC98AFF)]
        }
        return [.ink, .blue, .red, .green, .violet]
    }

    /// Palette plus eine selbst gewählte Farbe, falls sie nicht darin vorkommt.
    var swatches: [InkColor] {
        let base = Self.palette(for: lastPen)
        return base.contains(color) ? base : base + [color]
    }

    // MARK: Auswahl

    func selectPen(_ pen: PenKind) {
        tool = .pen(pen)
        lastPen = pen
        savePreferences()
    }

    func selectEraser(partial: Bool) {
        tool = .eraser(partial: partial)
        lastEraserPartial = partial
        savePreferences()
    }

    func selectColor(_ color: InkColor) {
        penColors[lastPen] = color
        if !isPen { tool = .pen(lastPen) } // Farbe wählen = wieder schreiben
        savePreferences()
    }

    func startPipette() {
        tool = .pipette
    }

    /// Ergebnis der Pipette. Ohne Treffer bleibt die Farbe, das Werkzeug wird wieder der Stift.
    func pickedColor(_ picked: InkColor?) {
        if let picked { penColors[lastPen] = picked }
        tool = .pen(lastPen)
        savePreferences()
    }

    func updateSettings(_ change: (inout PenSettings) -> Void) {
        var current = settings
        change(&current)
        let range = PenSettings.widthRange(for: lastPen)
        current.widthMillimeters = min(range.upperBound, max(range.lowerBound, current.widthMillimeters))
        penSettings[lastPen] = current
        savePreferences()
    }

    func setEraserMillimeters(_ value: Double) {
        eraserMillimeters = value
        savePreferences()
    }

    func setFingerDrawing(_ enabled: Bool) {
        fingerDrawing = enabled
        savePreferences()
    }

    // MARK: Verbindung zur Zeichenfläche

    func attach(_ canvas: InkCanvasView) {
        self.canvas = canvas
        loadIfReady()
    }

    func open(notebookID: UUID) {
        fileURL = URL.applicationSupportDirectory
            .appending(path: "Ink")
            .appending(path: notebookID.lowercasedString)
            .appending(path: "page-1.esro")
        loadIfReady()
    }

    func undo() { canvas?.undo() }
    func redo() { canvas?.redo() }

    func documentChanged(_ document: InkDocument) {
        canUndo = document.canUndo
        canRedo = document.canRedo
        pendingStrokes = document.strokes
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Sofort speichern (z. B. beim Verlassen des Notizbuchs).
    func saveNow() {
        saveTask?.cancel()
        guard let strokes = pendingStrokes, let fileURL else { return }
        pendingStrokes = nil
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try InkCodec.encode(strokes).write(to: fileURL, options: .atomic)
        } catch {
            print("Seite speichern fehlgeschlagen: \(error)")
        }
    }

    private func loadIfReady() {
        guard !loaded, let canvas, let fileURL else { return }
        loaded = true
        if let data = try? Data(contentsOf: fileURL), let strokes = try? InkCodec.decode(data) {
            canvas.load(strokes)
        }
    }

    // MARK: Einstellungen merken

    private struct Preferences: Codable {
        var settings: [String: PenSettings]
        var colors: [String: UInt32]
        var lastPen: String
        var eraserPartial: Bool
        var eraserMillimeters: Double
        var fingerDrawing: Bool
    }

    private static let preferencesKey = "esro.editor.preferences"

    private func savePreferences() {
        let prefs = Preferences(
            settings: Dictionary(uniqueKeysWithValues: penSettings.map { ($0.key.rawValue, $0.value) }),
            colors: Dictionary(uniqueKeysWithValues: penColors.map { ($0.key.rawValue, $0.value.rgba) }),
            lastPen: lastPen.rawValue,
            eraserPartial: lastEraserPartial,
            eraserMillimeters: eraserMillimeters,
            fingerDrawing: fingerDrawing)
        if let data = try? JSONEncoder().encode(prefs) {
            UserDefaults.standard.set(data, forKey: Self.preferencesKey)
        }
    }

    private func restorePreferences() {
        guard let data = UserDefaults.standard.data(forKey: Self.preferencesKey),
              let prefs = try? JSONDecoder().decode(Preferences.self, from: data)
        else { return }
        for (key, value) in prefs.settings {
            if let pen = PenKind(rawValue: key) { penSettings[pen] = value }
        }
        for (key, value) in prefs.colors {
            if let pen = PenKind(rawValue: key) { penColors[pen] = InkColor(rgba: value) }
        }
        lastPen = PenKind(rawValue: prefs.lastPen) ?? .ballpoint
        tool = .pen(lastPen)
        lastEraserPartial = prefs.eraserPartial
        eraserMillimeters = prefs.eraserMillimeters
        fingerDrawing = prefs.fingerDrawing
    }
}

extension PenKind {
    /// Reihenfolge in der Auswahl – der normale Stift zuerst.
    static let pickerOrder: [PenKind] = [.ballpoint, .fountain, .pencil, .highlighter]
}
extension InkColor {
    init(_ color: Color) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) {
            self.init(red: Double(r), green: Double(g), blue: Double(b), alpha: 1)
        } else {
            self = .ink
        }
    }
}

/// Ein Notizbuch zum Schreiben.
struct NotebookEditorView: View {
    let model: LibraryModel
    let notebookID: UUID

    @State private var editor = InkEditorModel()

    var body: some View {
        let notebook = model.notebook(notebookID)
        ZStack(alignment: .bottom) {
            InkCanvasRepresentable(
                editor: editor,
                template: notebook.map(PaperTemplate.of) ?? .blank)
                .ignoresSafeArea(edges: .bottom)
            VStack(spacing: 10) {
                if editor.tool == .pipette {
                    Label("Tippe auf eine Linie, um ihre Farbe zu übernehmen", systemImage: "eyedropper")
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .esroGlass(in: Capsule())
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                InkToolbar(editor: editor)
            }
            .padding(.bottom, 18)
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: editor.tool)
        }
        .background(LibraryBackground())
        .navigationTitle(notebook?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Rückgängig", systemImage: "arrow.uturn.backward") { editor.undo() }
                    .disabled(!editor.canUndo)
                Button("Wiederholen", systemImage: "arrow.uturn.forward") { editor.redo() }
                    .disabled(!editor.canRedo)
            }
        }
        .task {
            editor.open(notebookID: notebookID)
            if let notebook { model.markOpened(notebook) }
        }
        .onDisappear { editor.saveNow() }
    }
}

struct InkCanvasRepresentable: UIViewRepresentable {
    let editor: InkEditorModel
    let template: PaperTemplate

    func makeUIView(context: Context) -> PageScrollView {
        let view = PageScrollView(pageSize: CGSize(width: Page.a4.width, height: Page.a4.height))
        view.canvas.template = template
        view.canvas.onChange = { [weak editor] document in
            editor?.documentChanged(document)
        }
        view.canvas.onPickColor = { [weak editor] color in
            editor?.pickedColor(color)
        }
        editor.attach(view.canvas)
        return view
    }

    func updateUIView(_ view: PageScrollView, context: Context) {
        view.canvas.tool = editor.tool
        view.canvas.penColor = editor.color
        view.canvas.penSettings = editor.settings
        view.canvas.eraserRadius = editor.eraserMillimeters * PenSettings.pointsPerMillimeter
        view.canvas.template = template
        view.setFingerDrawing(editor.fingerDrawing)
    }
}

// MARK: - Werkzeugleiste

/// Stift und Radierer nebeneinander. Nochmals antippen öffnet die Einstellungen.
struct InkToolbar: View {
    let editor: InkEditorModel

    @State private var showPenOptions = false
    @State private var showEraserOptions = false

    var body: some View {
        HStack(spacing: 4) {
            toolButton("Stift", selected: editor.isPen) {
                if editor.isPen { showPenOptions = true } else { editor.selectPen(editor.lastPen) }
            } label: {
                ToolIcon(kind: .pen(editor.lastPen), ink: editor.color.swiftUIColor)
            }
            .popover(isPresented: $showPenOptions, arrowEdge: .bottom) {
                PenOptionsView(editor: editor)
            }

            toolButton("Radierer", selected: editor.isEraser) {
                if editor.isEraser { showEraserOptions = true } else { editor.selectEraser(partial: editor.lastEraserPartial) }
            } label: {
                ToolIcon(kind: editor.lastEraserPartial ? .pointEraser : .eraser)
            }
            .popover(isPresented: $showEraserOptions, arrowEdge: .bottom) {
                EraserOptionsView(editor: editor)
            }

            divider

            ForEach(editor.swatches, id: \.self) { swatch in
                let selected = swatch == editor.color && editor.isPen
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { editor.selectColor(swatch) }
                } label: {
                    Circle()
                        .fill(swatch.swiftUIColor)
                        .frame(width: 24, height: 24)
                        .overlay(Circle().stroke(Color.black.opacity(0.12), lineWidth: 1))
                        .padding(3)
                        .overlay(Circle().stroke(selected ? swatch.swiftUIColor : .clear, lineWidth: 2))
                        .scaleEffect(selected ? 1.1 : 1)
                }
                .buttonStyle(.plain)
            }

            ColorPicker("Eigene Farbe", selection: customColor, supportsOpacity: false)
                .labelsHidden()
                .frame(width: 36, height: 36)

            toolButton("Pipette", selected: editor.tool == .pipette) {
                editor.startPipette()
            } label: {
                ToolIcon(kind: .pipette)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .esroGlass(in: Capsule())
    }

    private var customColor: Binding<Color> {
        Binding(
            get: { editor.color.swiftUIColor },
            set: { editor.selectColor(InkColor($0)) })
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.25))
            .frame(width: 1, height: 28)
            .padding(.horizontal, 4)
    }

    private func toolButton<Label: View>(
        _ title: String,
        selected: Bool,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            label()
                .frame(width: 44, height: 44)
                .background(selected ? Esro.indigo.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(selected ? Esro.indigo : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Auswahl des Stifts und seiner Einstellungen.
struct PenOptionsView: View {
    let editor: InkEditorModel

    var body: some View {
        let pen = editor.lastPen
        let range = PenSettings.widthRange(for: pen)
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: "STIFT")
            VStack(spacing: 4) {
                ForEach(PenKind.pickerOrder, id: \.self) { option in
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { editor.selectPen(option) }
                    } label: {
                        HStack(spacing: 12) {
                            ToolIcon(kind: .pen(option), ink: (editor.penColors[option] ?? .ink).swiftUIColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(option.displayName).font(.body)
                                if option == .ballpoint {
                                    Text("Standard").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 8)
                            StrokePreview(
                                pen: option,
                                color: editor.penColors[option] ?? .ink,
                                settings: editor.penSettings[option] ?? .defaults(for: option))
                                .frame(width: 110, height: 30)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(option == pen ? Esro.indigo.opacity(0.12) : .clear,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            HStack {
                Text("Stärke")
                Spacer()
                Text(millimeters(editor.settings.widthMillimeters))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: binding(\.widthMillimeters), in: range, step: pen == .highlighter ? 0.5 : 0.05)
            HStack(spacing: 6) {
                ForEach(presets(for: pen), id: \.self) { value in
                    let selected = abs(editor.settings.widthMillimeters - value) < 0.01
                    Button(millimeters(value, unit: false)) {
                        editor.updateSettings { $0.widthMillimeters = value }
                    }
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(selected ? Esro.indigo.opacity(0.18) : Color.secondary.opacity(0.12), in: Capsule())
                    .foregroundStyle(selected ? Esro.indigo : .primary)
                    .buttonStyle(.plain)
                }
            }

            Divider()

            percentSlider("Stabilisierung", hint: "Ruhigere Linien, dafür etwas träger", value: binding(\.stabilization))
            percentSlider("Druckempfindlichkeit", hint: "Wie stark der Druck des Pencils die Linie verbreitert", value: binding(\.pressureSensitivity))

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Schreiben mit")
                Picker("Schreiben mit", selection: Binding(get: { editor.fingerDrawing }, set: { editor.setFingerDrawing($0) })) {
                    Text("Apple Pencil").tag(false)
                    Text("Pencil & Finger").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
        .padding(18)
        .frame(width: 360)
    }

    private func binding(_ keyPath: WritableKeyPath<PenSettings, Double>) -> Binding<Double> {
        Binding(
            get: { editor.settings[keyPath: keyPath] },
            set: { value in editor.updateSettings { $0[keyPath: keyPath] = value } })
    }

    private func presets(for pen: PenKind) -> [Double] {
        pen == .highlighter ? [2, 3, 5, 7, 10] : [0.1, 0.3, 0.5, 0.7, 1.0, 1.5, 2.0]
    }

    private func millimeters(_ value: Double, unit: Bool = true) -> String {
        let number = value.formatted(.number.precision(.fractionLength(1...2)))
        return unit ? "\(number) mm" : number
    }

    private func percentSlider(_ title: String, hint: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(value.wrappedValue.formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: 0...1)
            Text(hint).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Art und Größe des Radierers.
struct EraserOptionsView: View {
    let editor: InkEditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: "RADIERER")
            VStack(spacing: 4) {
                row(title: "Ganze Striche", subtitle: "Ein Wisch entfernt den ganzen Strich", partial: false)
                row(title: "Nur berührte Stellen", subtitle: "Wie ein echter Radiergummi", partial: true)
            }
            Divider()
            HStack {
                Text("Größe")
                Spacer()
                Text("\(editor.eraserMillimeters.formatted(.number.precision(.fractionLength(0...1)))) mm")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { editor.eraserMillimeters }, set: { editor.setEraserMillimeters($0) }), in: 1...15, step: 0.5)
        }
        .padding(18)
        .frame(width: 320)
    }

    private func row(title: String, subtitle: String, partial: Bool) -> some View {
        let selected = editor.lastEraserPartial == partial
        return Button {
            editor.selectEraser(partial: partial)
        } label: {
            HStack(spacing: 12) {
                ToolIcon(kind: partial ? .pointEraser : .eraser)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(selected ? Esro.indigo.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Probestrich mit den echten Stift-Einstellungen.
struct StrokePreview: View {
    let pen: PenKind
    let color: InkColor
    let settings: PenSettings

    var body: some View {
        Canvas { ctx, size in
            let n = 48
            let samples = (0..<n).map { i -> StrokeSample in
                let t = Double(i) / Double(n - 1)
                return StrokeSample(
                    location: InkPoint(4 + t * (size.width - 8), size.height / 2 + sin(t * 2 * .pi) * size.height * 0.28),
                    pressure: 0.3 + 0.5 * sin(t * .pi),
                    time: t * 0.35)
            }
            let stroke = Stroke(pen: pen, color: color, width: settings.widthPoints, samples: settings.prepared(samples))
            ctx.fill(Path(InkRenderer.path(for: stroke)), with: .color(color.swiftUIColor.opacity(pen.style.opacity)))
        }
    }
}

// MARK: - Symbole (eigene Strichzeichnungen im 24er-Raster)

enum ToolIconKind: Equatable {
    case pen(PenKind)
    case eraser
    case pointEraser
    case pipette
}

struct ToolIcon: View {
    let kind: ToolIconKind
    /// Farbiger Schnörkel unter Stiften: zeigt die aktuelle Tinte.
    var ink: Color?

    var body: some View {
        Canvas { context, size in
            var ctx = context
            ctx.scaleBy(x: size.width / 24, y: size.height / 24)
            let line = StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
            let paths = ToolIconPaths(kind)
            let tilt = CGAffineTransform(translationX: 12, y: 12).rotated(by: .pi / 4).translatedBy(x: -12, y: -12)
            ctx.stroke(paths.tilted.applying(tilt), with: .foreground, style: line)
            ctx.fill(paths.tiltedFill.applying(tilt), with: .foreground)
            ctx.stroke(paths.upright, with: .foreground, style: line)
            ctx.stroke(paths.dashed, with: .foreground, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [1.4, 1.8]))
            if let ink, case .pen = kind {
                var squiggle = Path()
                squiggle.move(to: CGPoint(x: 14, y: 21.2))
                squiggle.addCurve(to: CGPoint(x: 17.6, y: 21.2), control1: CGPoint(x: 15.2, y: 19.8), control2: CGPoint(x: 16.4, y: 22.6))
                squiggle.addCurve(to: CGPoint(x: 21, y: 21.2), control1: CGPoint(x: 18.8, y: 19.8), control2: CGPoint(x: 20, y: 22.6))
                ctx.stroke(squiggle, with: .color(ink), style: line)
            }
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}

/// Die Linien der Symbole. "tilted" wird um 45° gekippt (Spitze unten links).
private struct ToolIconPaths {
    var tilted = Path()
    var tiltedFill = Path()
    var upright = Path()
    var dashed = Path()

    init(_ kind: ToolIconKind) {
        switch kind {
        case .pen(.ballpoint):
            tilted.addLines([CGPoint(x: 10, y: 3.2), CGPoint(x: 14, y: 3.2), CGPoint(x: 14, y: 14.5),
                             CGPoint(x: 12, y: 19.1), CGPoint(x: 10, y: 14.5)])
            tilted.closeSubpath()
            tilted.move(to: CGPoint(x: 10, y: 14.5))
            tilted.addLine(to: CGPoint(x: 14, y: 14.5))
            tilted.move(to: CGPoint(x: 14, y: 4.4)) // Clip
            tilted.addLine(to: CGPoint(x: 15.3, y: 4.4))
            tilted.addLine(to: CGPoint(x: 15.3, y: 9.6))

        case .pen(.fountain):
            tilted.addRect(CGRect(x: 10.2, y: 2.8, width: 3.6, height: 5.4))
            tilted.move(to: CGPoint(x: 12, y: 20.8)) // Feder
            tilted.addLine(to: CGPoint(x: 8.6, y: 13.2))
            tilted.addCurve(to: CGPoint(x: 12, y: 8.2), control1: CGPoint(x: 8.6, y: 10.6), control2: CGPoint(x: 9.8, y: 8.2))
            tilted.addCurve(to: CGPoint(x: 15.4, y: 13.2), control1: CGPoint(x: 14.2, y: 8.2), control2: CGPoint(x: 15.4, y: 10.6))
            tilted.closeSubpath()
            tilted.move(to: CGPoint(x: 12, y: 14.2)) // Schlitz
            tilted.addLine(to: CGPoint(x: 12, y: 18.4))
            tiltedFill.addEllipse(in: CGRect(x: 11.3, y: 12.7, width: 1.4, height: 1.4))

        case .pen(.pencil):
            tilted.addLines([CGPoint(x: 10, y: 2.8), CGPoint(x: 14, y: 2.8), CGPoint(x: 14, y: 13.6),
                             CGPoint(x: 12, y: 20.2), CGPoint(x: 10, y: 13.6)])
            tilted.closeSubpath()
            tilted.move(to: CGPoint(x: 10, y: 5.4)) // Radiergummi-Ende
            tilted.addLine(to: CGPoint(x: 14, y: 5.4))
            tilted.addLines([CGPoint(x: 10, y: 13.6), CGPoint(x: 11, y: 14.8), CGPoint(x: 12, y: 13.6),
                             CGPoint(x: 13, y: 14.8), CGPoint(x: 14, y: 13.6)]) // Holzkante
            tiltedFill.addLines([CGPoint(x: 11.3, y: 18), CGPoint(x: 12.7, y: 18), CGPoint(x: 12, y: 20.2)])
            tiltedFill.closeSubpath()

        case .pen(.highlighter):
            tilted.addRect(CGRect(x: 9, y: 2.8, width: 6, height: 8.4))
            tilted.addRect(CGRect(x: 10, y: 11.2, width: 4, height: 3))
            tilted.addLines([CGPoint(x: 10.4, y: 14.2), CGPoint(x: 13.6, y: 14.2), CGPoint(x: 13.2, y: 19.8),
                             CGPoint(x: 10.4, y: 18.2)])
            tilted.closeSubpath()

        case .eraser:
            tilted.addRoundedRect(in: CGRect(x: 8.5, y: 3.5, width: 7, height: 16), cornerSize: CGSize(width: 1.8, height: 1.8))
            tilted.move(to: CGPoint(x: 8.5, y: 13.5))
            tilted.addLine(to: CGPoint(x: 15.5, y: 13.5))
            upright.move(to: CGPoint(x: 12.5, y: 21))
            upright.addLine(to: CGPoint(x: 20.5, y: 21))

        case .pointEraser:
            tilted.addRoundedRect(in: CGRect(x: 9, y: 2.5, width: 6, height: 13), cornerSize: CGSize(width: 1.6, height: 1.6))
            tilted.move(to: CGPoint(x: 9, y: 11))
            tilted.addLine(to: CGPoint(x: 15, y: 11))
            dashed.addEllipse(in: CGRect(x: 3.8, y: 14.3, width: 6.4, height: 6.4))

        case .pipette:
            tilted.addLines([CGPoint(x: 10.2, y: 8.5), CGPoint(x: 13.8, y: 8.5), CGPoint(x: 13.5, y: 17.7),
                             CGPoint(x: 12, y: 20.5), CGPoint(x: 10.5, y: 17.7)])
            tilted.closeSubpath()
            tilted.move(to: CGPoint(x: 9, y: 8.5))
            tilted.addLine(to: CGPoint(x: 15, y: 8.5))
            tilted.addRoundedRect(in: CGRect(x: 10.2, y: 2.4, width: 3.6, height: 4), cornerSize: CGSize(width: 1.8, height: 1.8))
        }
    }
}
