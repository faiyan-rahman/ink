import InkCore
import PDFKit
import PhotosUI
import SwiftUI
import UIKit

/// Die Hälften bei „Seite an Seite“. Allein gibt es nur `.primary`.
enum EditorPane: Hashable {
    case primary, secondary
}

/// Zustand des Editors: Werkzeug, Farben, Einstellungen pro Stift, Seiten.
/// Stift-Einstellungen und Farben merkt sich die App (UserDefaults).
/// Die Striche jeder Seite liegen als Datei auf dem Gerät; `PageBackup`
/// sichert diese Dateien in der Cloud.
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
    /// 0 = Deckblatt
    private(set) var currentPageIndex = 0
    private(set) var currentPageID: UUID?
    /// Lasso: auf der aktuellen Seite ist etwas ausgewählt.
    private(set) var hasSelection = false
    private(set) var recognizeShapes = true
    /// Ausgewählte Textblase oder Sticker auf der aktuellen Seite.
    private(set) var selectedElement: PageElement?
    /// Aussehen der nächsten Textblase: die zuletzt benutzte Einstellung.
    private(set) var textStyle = PageElement()
    /// Verschiebung der Werkzeugleiste gegenüber unten in der Mitte.
    private(set) var toolbarOffset = CGSize.zero
    /// An welchem Rand die Leiste senkrecht angedockt ist.
    private(set) var toolbarDock = ToolbarDock.free
    /// Ausgewählter PDF-Text.
    private(set) var selectedPDFText: String?
    /// Die laufende Suche in der PDF.
    private(set) var searchSession: PDFSearchSession?
    /// Vorderseite einer Lernkarte, während die Rückseite eingekreist wird.
    var pendingCardFront: Data?
    /// Das Lineal (`nil` = ausgeblendet). Es bleibt beim Blättern an seinem Platz.
    private(set) var ruler: Ruler?

    /// Die Hälfte, auf die Werkzeuge und Rückgängig gerade wirken.
    private(set) var activePane = EditorPane.primary
    /// Aktuelle Seite jeder Hälfte.
    private(set) var panePages: [EditorPane: (index: Int, id: UUID)] = [:]

    @ObservationIgnored private var notebookID: UUID?
    /// Zu welchem Notizbuch eine Seite gehört (es können zwei offen sein).
    @ObservationIgnored private var pageNotebooks: [UUID: UUID] = [:]
    @ObservationIgnored private var canvases: [UUID: InkCanvasView] = [:]
    @ObservationIgnored private var pending: [UUID: PageContent] = [:]
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// Neue Striche liegen jetzt in einer Datei und können gesichert werden.
    @ObservationIgnored var onSaved: (@MainActor () -> Void)?
    /// Für die Live-Übertragung.
    @ObservationIgnored var onLocalDelta: (@MainActor (UUID, PageDelta) -> Void)?
    @ObservationIgnored var onLiveStroke: (@MainActor (UUID, Stroke) -> Void)?
    /// Zu einer Seite blättern (Suche).
    @ObservationIgnored var onJumpToPage: (@MainActor (UUID) -> Void)?
    /// Stand, den die anderen Geräte schon kennen.
    @ObservationIgnored private var liveBaselines: [UUID: PageContent] = [:]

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

    func selectTextTool() {
        tool = .elements
    }

    func addSticker(_ sticker: String) {
        tool = .elements
        applyToolsToAll()
        currentCanvas?.addSticker(sticker)
    }

    func addImage(id: UUID, aspect: Double, width: Double) {
        tool = .elements
        applyToolsToAll()
        currentCanvas?.addImage(id: id, aspect: aspect, width: width)
    }

    func addNote() {
        tool = .elements
        applyToolsToAll()
        currentCanvas?.addNote()
    }

    func selectLaser() {
        tool = .laser
    }

    // MARK: PDF-Text

    func selectPDFText() {
        tool = .pdfText
    }

    func copySelectedText() {
        if let selectedPDFText { UIPasteboard.general.string = selectedPDFText }
    }

    func highlightSelectedText() {
        currentCanvas?.highlightTextSelection(color: penColors[.highlighter] ?? .highlightYellow)
    }

    func noteFromSelectedText() {
        guard let text = selectedPDFText else { return }
        currentCanvas?.clearTextSelection()
        tool = .elements
        applyToolsToAll()
        currentCanvas?.addNote(text: text)
    }

    func clearTextSelection() {
        currentCanvas?.clearTextSelection()
    }

    // MARK: PDF-Suche

    func startSearch(_ session: PDFSearchSession) {
        searchSession = session
        showSearchResults()
        if let page = session.current?.pageID { onJumpToPage?(page) }
    }

    func moveSearch(forward: Bool) {
        guard var session = searchSession else { return }
        if forward {
            session.cursor.next()
        } else {
            session.cursor.previous()
        }
        searchSession = session
        showSearchResults()
        if let page = session.current?.pageID { onJumpToPage?(page) }
    }

    func endSearch() {
        searchSession = nil
        showSearchResults()
    }

    /// Treffer auf allen geladenen Seiten zeigen, auch auf den Nachbarn.
    private func showSearchResults() {
        for (pageID, canvas) in canvases { showSearchResults(on: canvas, pageID: pageID) }
    }

    private func showSearchResults(on canvas: InkCanvasView, pageID: UUID) {
        guard let session = searchSession else {
            canvas.showSearchHits(all: [], current: [])
            return
        }
        let current = session.current
        let all = session.hits.filter { $0.pageID == pageID && $0.id != current?.id }.flatMap(\.rects)
        canvas.showSearchHits(all: all, current: current?.pageID == pageID ? (current?.rects ?? []) : [])
    }

    func updateSelectedElement(_ change: (inout PageElement) -> Void) {
        currentCanvas?.updateSelectedElement(change)
        if let selectedElement, selectedElement.kind == .text {
            textStyle = textStyle.withStyle(of: selectedElement)
            savePreferences()
        }
    }

    func deleteSelectedElement() { currentCanvas?.deleteSelectedElement() }
    func duplicateSelectedElement() { currentCanvas?.duplicateSelectedElement() }
    func deselectElement() { currentCanvas?.deselectElement() }

    func setToolbarOffset(_ offset: CGSize) {
        toolbarOffset = offset
        savePreferences()
    }

    func setToolbarPlacement(dock: ToolbarDock, offset: CGSize) {
        toolbarDock = dock
        setToolbarOffset(offset)
    }

    func toggleRuler() {
        if ruler != nil {
            setRuler(nil)
        } else if let canvas = currentCanvas {
            setRuler(Ruler(center: InkPoint(canvas.bounds.midX, canvas.bounds.midY), thickness: 52))
        }
    }

    private func setRuler(_ new: Ruler?) {
        ruler = new
        for canvas in canvases.values { canvas.ruler = new }
    }

    func selectColor(_ color: InkColor) {
        if selectedElement != nil {
            updateSelectedElement { $0.color = color } // Farbe des ausgewählten Textes
            return
        }
        if tool == .lasso, hasSelection {
            currentCanvas?.recolorSelection(color) // Auswahl umfärben
            return
        }
        penColors[lastPen] = color
        if !isPen { tool = .pen(lastPen) } // Farbe wählen = wieder schreiben
        savePreferences()
    }

    func startPipette() {
        tool = .pipette
    }

    func selectLasso() {
        tool = .lasso
    }

    func setRecognizeShapes(_ enabled: Bool) {
        recognizeShapes = enabled
        savePreferences()
    }

    // Auswahl (Lasso)
    func deleteSelection() { currentCanvas?.deleteSelection() }
    func duplicateSelection() { currentCanvas?.duplicateSelection() }
    func clearSelection() { currentCanvas?.clearSelection() }
    func selectionImage() -> Data? { currentCanvas?.selectionImage() }

    private var currentCanvas: InkCanvasView? {
        currentPageID.flatMap { canvases[$0] }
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

    // MARK: Seiten

    func open(notebookID: UUID) {
        self.notebookID = notebookID
    }

    /// Die andere Hälfte wird aktiv. Auswahlen gelten nur in einer.
    func activate(_ pane: EditorPane) {
        guard pane != activePane else { return }
        currentCanvas?.clearSelection()
        currentCanvas?.deselectElement()
        currentCanvas?.clearTextSelection()
        selectedPDFText = nil
        hasSelection = false
        selectedElement = nil
        activePane = pane
        if let page = panePages[pane] {
            currentPageIndex = page.index
            currentPageID = page.id
        }
        refreshHistory()
    }

    func closeSecondaryPane() {
        activate(.primary)
        panePages[.secondary] = nil
    }

    /// Der Pager hat eine Seite geladen.
    func attach(_ canvas: InkCanvasView, pageID: UUID, pane: EditorPane, notebookID: UUID) {
        pageNotebooks[pageID] = notebookID
        canvases[pageID] = canvas
        canvas.onActivate = { [weak self] in self?.activate(pane) }
        applyTools(to: canvas)
        canvas.onChange = { [weak self] document in
            self?.documentChanged(document, pageID: pageID)
        }
        canvas.onPickColor = { [weak self] color in
            self?.pickedColor(color)
        }
        canvas.onSelectionChange = { [weak self] selected in
            guard let self, pageID == self.currentPageID else { return }
            self.hasSelection = selected
        }
        canvas.onElementChange = { [weak self] element in
            guard let self, pageID == self.currentPageID else { return }
            self.selectedElement = element
        }
        canvas.onRulerChange = { [weak self] changed in self?.setRuler(changed) }
        canvas.ruler = ruler
        canvas.onLiveStroke = { [weak self] stroke in self?.onLiveStroke?(pageID, stroke) }
        canvas.onTextSelection = { [weak self] text in
            guard let self, pageID == self.currentPageID else { return }
            self.selectedPDFText = text
        }
        showSearchResults(on: canvas, pageID: pageID)
        canvas.load(content(for: pageID))
        liveBaselines[pageID] = canvas.document.content
        if pageID == currentPageID { refreshHistory() }
    }

    /// Der Pager entlädt eine Seite (zu weit weggeblättert).
    func release(pageID: UUID) {
        canvases[pageID]?.deselectElement()
        saveNow()
        canvases[pageID] = nil
        liveBaselines[pageID] = nil
    }

    /// Fertige Änderung von einem anderen Gerät. Seiten, die hier nicht offen sind,
    /// bekommen sie über den normalen Abgleich.
    func applyRemote(_ delta: PageDelta, pageID: UUID) {
        guard let canvas = canvases[pageID] else { return }
        canvas.applyRemote(delta)
        liveBaselines[pageID] = canvas.document.content
    }

    func showRemoteLiveStroke(_ stroke: Stroke, pageID: UUID) {
        canvases[pageID]?.showRemoteLiveStroke(stroke)
    }

    func setCurrentPage(index: Int, id: UUID, pane: EditorPane) {
        panePages[pane] = (index, id)
        guard pane == activePane else { return }
        if id != currentPageID {
            currentCanvas?.clearSelection()
            currentCanvas?.deselectElement()
            currentCanvas?.clearTextSelection()
            hasSelection = false
            selectedElement = nil
            selectedPDFText = nil
        }
        currentPageIndex = index
        currentPageID = id
        refreshHistory()
    }

    func undo() { currentPageID.flatMap { canvases[$0] }?.undo() }
    func redo() { currentPageID.flatMap { canvases[$0] }?.redo() }

    func applyTools(to canvas: InkCanvasView) {
        canvas.tool = tool
        canvas.penColor = color
        canvas.penSettings = settings
        canvas.eraserRadius = eraserMillimeters * PenSettings.pointsPerMillimeter
        canvas.allowsFingerDrawing = fingerDrawing
        canvas.recognizesShapes = recognizeShapes
        canvas.newTextStyle = textStyle
    }

    func applyToolsToAll() {
        for canvas in canvases.values { applyTools(to: canvas) }
    }

    private func refreshHistory() {
        let document = currentPageID.flatMap { canvases[$0]?.document }
        canUndo = document?.canUndo ?? false
        canRedo = document?.canRedo ?? false
    }

    private func documentChanged(_ document: InkDocument, pageID: UUID) {
        if pageID == currentPageID {
            canUndo = document.canUndo
            canRedo = document.canRedo
        }
        let content = document.content
        pending[pageID] = content
        if let onLocalDelta {
            let delta = PageDelta.diff(from: liveBaselines[pageID] ?? PageContent(), to: content)
            liveBaselines[pageID] = content
            if !delta.isEmpty { onLocalDelta(pageID, delta) }
        }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Alles Ungespeicherte sofort schreiben (z. B. beim Verlassen des Notizbuchs).
    func saveNow() {
        saveTask?.cancel()
        let hadChanges = !pending.isEmpty
        for (pageID, content) in pending {
            guard let url = fileURL(for: pageID) else { continue }
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try InkCodec.encode(content).write(to: url, options: .atomic)
            } catch {
                print("Seite speichern fehlgeschlagen: \(error)")
            }
        }
        pending = [:]
        if hadChanges { onSaved?() }
    }

    /// Die Datei einer Seite wurde aus der Cloud ersetzt. Striche, die die
    /// offene Seite schon hat, bleiben dabei erhalten.
    func reloadFromDisk(pageID: UUID) {
        guard let canvas = canvases[pageID] else { return }
        let onDisk = fileContent(for: pageID)
        if pending[pageID] == nil {
            // Hier ist alles gespeichert: Die neue Datei gilt, auch für Radiertes.
            // Stimmt sie schon (die Live-Übertragung war schneller), bleibt Rückgängig erhalten.
            if canvas.document.content != onDisk { canvas.load(onDisk) }
        } else {
            // Noch nicht Gespeichertes darf nicht verloren gehen.
            let merged = PageContent.merged(remote: onDisk, local: canvas.document.content)
            canvas.load(merged)
            pending[pageID] = merged
            saveNow()
        }
        liveBaselines[pageID] = canvas.document.content
        if pageID == currentPageID { refreshHistory() }
    }

    /// Früher gab es nur eine Datei pro Notizbuch – sie wird zur ersten Seite.
    func migrateLegacyPage(to pageID: UUID) {
        guard let notebookID, Self.moveLegacyPage(notebookID: notebookID, to: pageID) else { return }
        canvases[pageID]?.load(content(for: pageID))
    }

    static func hasLegacyPage(notebookID: UUID) -> Bool {
        FileManager.default.fileExists(atPath: legacyPageURL(notebookID: notebookID).path(percentEncoded: false))
    }

    /// Gibt zurück, ob die alte Datei umgezogen ist.
    @discardableResult
    static func moveLegacyPage(notebookID: UUID, to pageID: UUID) -> Bool {
        let target = pageFileURL(notebookID: notebookID, pageID: pageID)
        guard hasLegacyPage(notebookID: notebookID),
              !FileManager.default.fileExists(atPath: target.path(percentEncoded: false))
        else { return false }
        return (try? FileManager.default.moveItem(at: legacyPageURL(notebookID: notebookID), to: target)) != nil
    }

    private static func legacyPageURL(notebookID: UUID) -> URL {
        directory(for: notebookID).appending(path: "page-1.esro")
    }

    /// Was gerade auf einer Seite liegt (offen, noch ungespeichert oder aus der Datei).
    func pageContent(for page: Page) -> PageContent {
        pageNotebooks[page.id] = page.notebookID
        return canvases[page.id]?.document.content ?? content(for: page.id)
    }

    /// Vorschaubild einer Seite (Papier + Striche).
    func thumbnail(for page: Page, width: CGFloat) -> UIImage {
        let size = CGSize(width: page.width, height: page.height)
        let scale = width / size.width
        let spec = PaperSpec(encoded: page.template)
        let content = pageContent(for: page)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: size.height * scale))
        return renderer.image { context in
            let cg = context.cgContext
            cg.scaleBy(x: scale, y: scale)
            if let ref = page.pdfRef {
                if let url = PDFFiles.shared.localURL(for: ref.documentID),
                   let source = PDFDocument(url: url)?.page(at: ref.pageIndex) {
                    PDFRendering.draw(source, in: cg, size: size)
                } else {
                    cg.setFillColor(UIColor.white.cgColor)
                    cg.fill(CGRect(origin: .zero, size: size))
                }
            } else {
                PaperRenderer.draw(spec, in: cg, size: size, dirty: CGRect(origin: .zero, size: size))
            }
            for stroke in content.strokes {
                InkRenderer.fill(InkRenderer.path(for: stroke), stroke: stroke, in: cg)
            }
            for element in content.elements {
                ElementStyle.draw(element, in: cg)
            }
        }
    }

    private func content(for pageID: UUID) -> PageContent {
        if let unsaved = pending[pageID] { return unsaved }
        return fileContent(for: pageID)
    }

    private func fileContent(for pageID: UUID) -> PageContent {
        guard let url = fileURL(for: pageID),
              let data = try? Data(contentsOf: url),
              let content = try? InkCodec.decodeContent(data)
        else { return PageContent() }
        return content
    }

    private func fileURL(for pageID: UUID) -> URL? {
        (pageNotebooks[pageID] ?? notebookID).map { Self.pageFileURL(notebookID: $0, pageID: pageID) }
    }

    static func pageFileURL(notebookID: UUID, pageID: UUID) -> URL {
        directory(for: notebookID).appending(path: "\(pageID.lowercasedString).esro")
    }

    static func directory(for notebookID: UUID) -> URL {
        URL.applicationSupportDirectory
            .appending(path: "Ink")
            .appending(path: notebookID.lowercasedString)
    }

    // MARK: Einstellungen merken

    private struct Preferences: Codable {
        var settings: [String: PenSettings]
        var colors: [String: UInt32]
        var lastPen: String
        var eraserPartial: Bool
        var eraserMillimeters: Double
        var fingerDrawing: Bool
        var recognizeShapes: Bool?
        var textStyle: PageElement?
        var toolbarX: Double?
        var toolbarY: Double?
        var toolbarDock: String?
    }

    private static let preferencesKey = "esro.editor.preferences"

    private func savePreferences() {
        let prefs = Preferences(
            settings: Dictionary(uniqueKeysWithValues: penSettings.map { ($0.key.rawValue, $0.value) }),
            colors: Dictionary(uniqueKeysWithValues: penColors.map { ($0.key.rawValue, $0.value.rgba) }),
            lastPen: lastPen.rawValue,
            eraserPartial: lastEraserPartial,
            eraserMillimeters: eraserMillimeters,
            fingerDrawing: fingerDrawing,
            recognizeShapes: recognizeShapes,
            textStyle: textStyle,
            toolbarX: Double(toolbarOffset.width),
            toolbarY: Double(toolbarOffset.height),
            toolbarDock: toolbarDock.rawValue)
        if let data = try? JSONEncoder().encode(prefs) {
            UserDefaults.standard.set(data, forKey: Self.preferencesKey)
        }
    }

    private func restorePreferences() {
        guard let data = UserDefaults.standard.data(forKey: Self.preferencesKey),
              let prefs = try? JSONDecoder().decode(Preferences.self, from: data)
        else { return }
        if let style = prefs.textStyle { textStyle = style }
        toolbarOffset = CGSize(width: prefs.toolbarX ?? 0, height: prefs.toolbarY ?? 0)
        toolbarDock = prefs.toolbarDock.flatMap(ToolbarDock.init(rawValue:)) ?? .free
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
        recognizeShapes = prefs.recognizeShapes ?? true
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

/// Hält das gerade offene Notizbuch. Ein Tab-Wechsel tauscht den Editor aus,
/// ohne durch die Bibliothek zu gehen.
struct NotebookWorkspace: View {
    let model: LibraryModel
    /// Zurück in die Bibliothek.
    let onLeave: () -> Void

    @State private var activeID: UUID
    /// Das zweite Notizbuch bei „Seite an Seite“.
    @State private var secondaryID: UUID?

    init(model: LibraryModel, notebookID: UUID, onLeave: @escaping () -> Void) {
        self.model = model
        self.onLeave = onLeave
        _activeID = State(initialValue: notebookID)
    }

    var body: some View {
        NotebookEditorView(
            model: model,
            notebookID: activeID,
            secondaryID: $secondaryID,
            onSelectNotebook: { id in
                // Dasselbe Notizbuch kann nicht in beiden Hälften liegen.
                if id == secondaryID { secondaryID = nil }
                withAnimation(.easeInOut(duration: 0.2)) { activeID = id }
            },
            onCloseNotebook: close,
            onLeave: onLeave)
            .id(activeID) // eigener Editor-Zustand für jedes Notizbuch
            .transition(.opacity)
    }

    private func close(_ notebookID: UUID) {
        let next = model.closeTab(notebookID)
        if notebookID == secondaryID { secondaryID = nil }
        guard notebookID == activeID else { return }
        if next == secondaryID { secondaryID = nil }
        if let next {
            withAnimation(.easeInOut(duration: 0.2)) { activeID = next }
        } else {
            onLeave()
        }
    }
}

/// Die offenen Notizbücher in der oberen Leiste.
struct NotebookTabStrip: View {
    let model: LibraryModel
    let activeID: UUID
    let onSelect: (UUID) -> Void
    let onClose: (UUID) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(model.tabNotebooks) { notebook in
                    tab(notebook)
                }
                let closed = model.closedRecentNotebooks
                if !closed.isEmpty {
                    Menu {
                        ForEach(closed) { notebook in
                            Button(notebook.title.isEmpty ? "Ohne Titel" : notebook.title) { onSelect(notebook.id) }
                        }
                    } label: {
                        Image(systemName: "plus.circle")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("Notizbuch wieder öffnen")
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func tab(_ notebook: Notebook) -> some View {
        let active = notebook.id == activeID
        return HStack(spacing: 0) {
            Button {
                if !active { onSelect(notebook.id) }
            } label: {
                Text(notebook.title.isEmpty ? "Ohne Titel" : notebook.title)
                    .font(.footnote.weight(active ? .semibold : .regular))
                    .lineLimit(1)
                    .frame(maxWidth: 130)
                    .padding(.leading, 12)
                    .padding(.trailing, 2)
                    .frame(height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                onClose(notebook.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tab schließen")
        }
        .foregroundStyle(active ? Esro.indigo : Color.primary)
        .background(active ? Esro.indigo.opacity(0.15) : Color.secondary.opacity(0.1), in: Capsule())
    }
}

/// Ein Notizbuch zum Schreiben: Seiten wischen, Deckblatt vorne.
struct NotebookEditorView: View {
    let model: LibraryModel
    let notebookID: UUID
    @Binding var secondaryID: UUID?
    let onSelectNotebook: (UUID) -> Void
    let onCloseNotebook: (UUID) -> Void
    let onLeave: () -> Void

    @State private var editor = InkEditorModel()
    @State private var jumpTo: UUID?
    @State private var jumpSecondary: UUID?
    @State private var splitRatio: CGFloat = 0.5
    @State private var splitDragStart: CGFloat?
    @State private var showSplitPicker = false
    @State private var cardCapture: CardCapture?
    @State private var showSearch = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showPages = false
    @State private var pagesTab = PageOverviewTab.pages
    @State private var showExport = false
    @State private var namingPage: Page?
    @State private var sectionName = ""
    @Environment(\.scenePhase) private var scenePhase

    /// Das Notizbuch der aktiven Hälfte: Darauf wirken obere Leiste und Seitenaktionen.
    private var activeNotebookID: UUID {
        editor.activePane == .secondary ? (secondaryID ?? notebookID) : notebookID
    }

    private func pageInfos(for id: UUID) -> [NotebookPagerView.PageInfo] {
        let notebook = model.notebook(id)
        let cover = notebook.map(CoverStyle.of) ?? .nebula
        let title = notebook?.title ?? ""
        return model.pages(in: id).map { page in
            let isCover = page.template == PaperSpec.coverTemplate
            let pdf = page.pdfRef
            return NotebookPagerView.PageInfo(
                id: page.id,
                size: CGSize(width: page.width, height: page.height),
                paper: isCover || pdf != nil ? nil : PaperSpec(encoded: page.template),
                cover: cover,
                title: title,
                pdf: pdf,
                coverPhoto: notebook?.coverPhotoID)
        }
    }

    private func jump(to pageID: UUID) {
        if editor.activePane == .secondary {
            jumpSecondary = pageID
        } else {
            jumpTo = pageID
        }
    }

    private func paneLabel(_ pane: EditorPane, notebookID id: UUID) -> String {
        NotebookIndex.pageLabel(index: editor.panePages[pane]?.index ?? 0, pages: model.pages(in: id))
    }

    /// Eine Hälfte: Seiten wischen, bei zwei Hälften mit kleinem Kopf darüber.
    @ViewBuilder
    private func paneView(_ pane: EditorPane, notebookID id: UUID, jumpTo binding: Binding<UUID?>) -> some View {
        let pager = NotebookPagerRepresentable(
            editor: editor,
            pane: pane,
            notebookID: id,
            pages: pageInfos(for: id),
            jumpTo: binding)
        // Immer dieselbe Ansicht: Sonst springt die erste Hälfte beim Öffnen der
        // zweiten zurück auf ihre erste Seite.
        pager.overlay(alignment: .top) {
            if secondaryID != nil {
                paneHeader(pane, notebookID: id)
                    .padding(.top, 66)
            }
        }
    }

    private func paneHeader(_ pane: EditorPane, notebookID id: UUID) -> PaneHeader {
        PaneHeader(
            title: model.notebook(id)?.title ?? "",
            pageLabel: paneLabel(pane, notebookID: id),
            isActive: editor.activePane == pane,
            canClose: pane == .secondary,
            onActivate: { editor.activate(pane) },
            onClose: { closeSecondary() })
    }

    private func closeSecondary() {
        editor.saveNow()
        editor.closeSecondaryPane()
        secondaryID = nil
    }

    private var panes: some View {
        GeometryReader { proxy in
            let handle: CGFloat = 14
            let total = proxy.size.width
            HStack(spacing: 0) {
                paneView(.primary, notebookID: notebookID, jumpTo: $jumpTo)
                    .frame(width: secondaryID == nil ? total : max(0, total * splitRatio - handle / 2))
                if let secondaryID {
                    SplitHandle()
                        .frame(width: handle)
                        .gesture(
                            DragGesture(coordinateSpace: .global)
                                .onChanged { value in
                                    let start = splitDragStart ?? splitRatio
                                    splitDragStart = start
                                    splitRatio = min(0.7, max(0.3, start + value.translation.width / max(1, total)))
                                }
                                .onEnded { _ in splitDragStart = nil })
                    paneView(.secondary, notebookID: secondaryID, jumpTo: $jumpSecondary)
                        .id(secondaryID)
                }
            }
        }
    }

    var body: some View {
        let activeID = activeNotebookID
        let notebook = model.notebook(activeID)
        let pages = model.pages(in: activeID)
        let title = notebook?.title ?? ""
        let currentPage = pages.first(where: { $0.id == editor.currentPageID })
        ZStack(alignment: .bottom) {
            panes
                .ignoresSafeArea(edges: .bottom)
            ToolDock(
                editor: editor,
                model: model,
                isPDF: model.pdfNotebookIDs.contains(activeID),
                onMakeCard: { makeCard() },
                onShowSearch: { showSearch = true })
        }
        .overlay(alignment: .top) {
            EditorTopBar(
                title: title,
                pageLabel: NotebookIndex.pageLabel(index: editor.currentPageIndex, pages: pages),
                editor: editor,
                model: model,
                notebookID: notebookID,
                onSelectNotebook: onSelectNotebook,
                onCloseNotebook: onCloseNotebook,
                canDeletePage: currentPage.map { $0.template != PaperSpec.coverTemplate } ?? false,
                onBack: {
                    editor.deselectElement()
                    editor.saveNow()
                    onLeave()
                },
                onShowPages: {
                    pagesTab = .pages
                    showPages = true
                },
                onShowIndex: {
                    pagesTab = .sections
                    showPages = true
                },
                currentPage: currentPage,
                onToggleBookmark: { page in model.setBookmark(!page.isBookmarked, on: page) },
                onNameSection: { page in
                    sectionName = page.sectionTitle ?? ""
                    namingPage = page
                },
                onExport: { showExport = true },
                canSearch: model.pdfNotebookIDs.contains(activeID),
                onSearch: { showSearch = true },
                canSplit: sizeClass != .compact,
                isSplit: secondaryID != nil,
                onToggleSplit: {
                    if secondaryID == nil {
                        showSplitPicker = true
                    } else {
                        closeSecondary()
                    }
                },
                onAddPage: { addPage(after: editor.currentPageID) },
                onAddPageAtEnd: { addPage(after: nil) },
                onDeletePage: { deleteCurrent(in: pages) })
                .padding(.horizontal, 14)
                .padding(.top, 8)
        }
        .background(EditorBackground())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showPages) {
            PageOverviewSheet(
                model: model,
                notebookID: activeID,
                editor: editor,
                initialTab: pagesTab,
                onSelect: { jump(to: $0) },
                onAdd: { addPage(after: nil) })
        }
        .sheet(isPresented: $showExport) {
            PDFExportSheet(model: model, notebookID: activeID, editor: editor)
        }
        .sheet(isPresented: $showSearch) {
            PDFSearchSheet(model: model, notebookID: activeID, editor: editor)
        }
        .sheet(item: $cardCapture) { capture in
            LassoCardSheet(model: model, capture: capture) { front in
                editor.pendingCardFront = front
                editor.selectLasso()
            }
        }
        .sheet(isPresented: $showSplitPicker) {
            SplitPickerSheet(model: model, excluding: notebookID) { id in
                secondaryID = id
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
        .task {
            editor.open(notebookID: notebookID)
            editor.onSaved = { [model] in model.pageSaved() }
            model.onPageFileChanged = { [editor] pageID in editor.reloadFromDisk(pageID: pageID) }
            model.pageFileObserver = notebookID
            model.openTab(notebookID)
            let live = model.live
            editor.onJumpToPage = { pageID in jump(to: pageID) }
            editor.onLocalDelta = { pageID, delta in live.sendDelta(pageID: pageID, delta: delta) }
            editor.onLiveStroke = { pageID, stroke in live.sendLiveStroke(pageID: pageID, stroke: stroke) }
            live.onRemoteDelta = { [editor] pageID, delta in editor.applyRemote(delta, pageID: pageID) }
            live.onRemoteStroke = { [editor] pageID, stroke in editor.showRemoteLiveStroke(stroke, pageID: pageID) }
            model.ensurePages(for: notebookID)
            if let notebook { model.markOpened(notebook) }
        }
        // Nur die Hauptseite: Alte Dateien gehören nie in die zweite Hälfte.
        .onChange(of: model.pages(in: notebookID).map(\.id), initial: true) { _, ids in
            if ids.count > 1 { editor.migrateLegacyPage(to: ids[1]) }
        }
        .onChange(of: scenePhase) { _, phase in
            // Die App kann jederzeit beendet werden: Seite schreiben und sichern.
            if phase != .active { editor.saveNow() }
            if phase == .background { model.syncNow() }
        }
        .onChange(of: editor.currentPageID, initial: true) { _, pageID in
            model.live.updatePosition(notebookID: activeNotebookID, pageID: pageID)
        }
        .onChange(of: model.live.followedPosition, initial: true) { _, position in
            follow(position)
        }
        .onChange(of: secondaryID, initial: true) { _, id in
            guard let id else { return }
            model.ensurePages(for: id)
            if let opened = model.notebook(id) { model.markOpened(opened) }
        }
        .onChange(of: secondaryID.flatMap { model.notebook($0) } == nil) { _, gone in
            // Notizbuch der zweiten Hälfte wurde gelöscht.
            if gone, secondaryID != nil { closeSecondary() }
        }
        .onDisappear {
            editor.deselectElement()
            editor.saveNow()
            if model.pageFileObserver == notebookID {
                model.onPageFileChanged = nil
                model.pageFileObserver = nil
                model.live.onRemoteDelta = nil
                model.live.onRemoteStroke = nil
                model.live.updatePosition(notebookID: nil, pageID: nil)
            }
            model.syncNow()
        }
    }

    /// Aus der Lasso-Auswahl wird eine Karte (oder die Rückseite der angefangenen).
    private func makeCard() {
        guard let image = editor.selectionImage() else { return }
        if let front = editor.pendingCardFront {
            editor.pendingCardFront = nil
            cardCapture = CardCapture(front: front, back: image)
        } else {
            cardCapture = CardCapture(front: image, back: nil)
        }
        editor.clearSelection()
    }

    /// Dem anderen Gerät hinterher: anderes Notizbuch öffnen, zur selben Seite blättern.
    private func follow(_ position: LivePosition?) {
        guard let position, let target = position.notebookID else { return }
        guard model.notebook(target) != nil else {
            model.syncNow() // noch nicht angekommen
            return
        }
        if target != notebookID {
            onSelectNotebook(target)
            return
        }
        editor.activate(.primary)
        guard let pageID = position.pageID, pageID != editor.currentPageID else { return }
        // Seite noch unbekannt: Der Sprung bleibt vorgemerkt, bis sie da ist.
        if !model.pages(in: notebookID).contains(where: { $0.id == pageID }) { model.syncNow() }
        jumpTo = pageID
    }

    private func addPage(after pageID: UUID?) {
        jump(to: model.addPage(to: activeNotebookID, after: pageID))
    }

    private func deleteCurrent(in pages: [Page]) {
        guard let id = editor.currentPageID, let page = pages.first(where: { $0.id == id }) else { return }
        model.deletePage(page)
    }
}

/// Griff zwischen den Hälften: ziehen verteilt den Platz neu.
struct SplitHandle: View {
    var body: some View {
        ZStack {
            Color.clear
            Capsule()
                .fill(Color.secondary.opacity(0.45))
                .frame(width: 4, height: 56)
        }
        .contentShape(Rectangle())
        .accessibilityLabel("Platz zwischen den Hälften verteilen")
    }
}

/// Kopf einer Hälfte: zeigt, was offen ist und welche Hälfte gerade aktiv ist.
struct PaneHeader: View {
    let title: String
    let pageLabel: String
    let isActive: Bool
    let canClose: Bool
    let onActivate: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onActivate) {
                HStack(spacing: 6) {
                    Text(title.isEmpty ? "Ohne Titel" : title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text(pageLabel)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            if canClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Zweite Hälfte schließen")
            }
        }
        .foregroundStyle(isActive ? Esro.indigo : Color.primary)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(isActive ? Esro.indigo.opacity(0.16) : Color.clear, in: Capsule())
        .esroGlass(in: Capsule())
        .frame(maxWidth: 340)
    }
}

/// Auswahl für die zweite Hälfte: zuletzt benutzte zuerst.
struct SplitPickerSheet: View {
    let model: LibraryModel
    let excluding: UUID
    let onPick: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss

    private var choices: [Notebook] {
        let recent = model.recent.filter { $0.id != excluding }
        let known = Set(recent.map(\.id))
        return recent + model.notebooks.filter { $0.id != excluding && !known.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if choices.isEmpty {
                    ContentUnavailableView(
                        "Nichts zum Öffnen",
                        systemImage: "rectangle.split.2x1",
                        description: Text("Lege ein zweites Notizbuch an oder importiere eine PDF."))
                } else {
                    List(choices) { notebook in
                        Button {
                            onPick(notebook.id)
                            dismiss()
                        } label: {
                            Label(
                                notebook.title.isEmpty ? "Ohne Titel" : notebook.title,
                                systemImage: model.pdfNotebookIDs.contains(notebook.id) ? "doc.richtext" : "book.closed")
                        }
                    }
                }
            }
            .navigationTitle("Seite an Seite öffnen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
        }
    }
}

struct NotebookPagerRepresentable: UIViewRepresentable {
    let editor: InkEditorModel
    let pane: EditorPane
    let notebookID: UUID
    let pages: [NotebookPagerView.PageInfo]
    @Binding var jumpTo: UUID?

    func makeUIView(context: Context) -> NotebookPagerView {
        let pager = NotebookPagerView(frame: .zero)
        let pane = pane, notebookID = notebookID
        pager.provideCanvas = { [weak editor] canvas, id in
            editor?.attach(canvas, pageID: id, pane: pane, notebookID: notebookID)
        }
        pager.releaseCanvas = { [weak editor] id in editor?.release(pageID: id) }
        pager.onPageChange = { [weak editor] index, id in editor?.setCurrentPage(index: index, id: id, pane: pane) }
        return pager
    }

    static func dismantleUIView(_ pager: NotebookPagerView, coordinator: ()) {
        pager.releaseAll()
    }

    func updateUIView(_ pager: NotebookPagerView, context: Context) {
        // Diese Werte lesen, damit SwiftUI bei Änderungen neu aktualisiert.
        _ = (editor.tool, editor.color, editor.settings, editor.eraserMillimeters, editor.recognizeShapes, editor.textStyle)
        pager.fingerDrawing = editor.fingerDrawing
        pager.setPages(pages)
        editor.applyToolsToAll()
        if let target = jumpTo, pager.scroll(toPage: target, animated: true) {
            DispatchQueue.main.async { jumpTo = nil }
        }
    }
}

// MARK: - Werkzeugleiste

/// Wo die Werkzeugleiste liegt: frei (waagerecht) oder senkrecht an einem Rand.
enum ToolbarDock: String {
    case free, left, right
}

/// Die Leisten: frei verschiebbar. An den linken oder rechten Rand geschoben,
/// legt sich die Werkzeugleiste senkrecht dorthin und bleibt. Vom Rand weggezogen,
/// wird sie wieder waagerecht. Sie bleibt immer ganz im Bild, auch mit Tastatur.
struct ToolDock: View {
    let editor: InkEditorModel
    let model: LibraryModel
    let isPDF: Bool
    let onMakeCard: () -> Void
    let onShowSearch: () -> Void

    @State private var showPhotos = false
    @State private var photoItem: PhotosPickerItem?
    @State private var photoPurpose = PhotoPurpose.page
    @State private var cutout: CutoutSource?
    @State private var importFailed = false
    @State private var toolbarSize = CGSize.zero
    @State private var barsSize = CGSize.zero
    /// Waagerechte Breite, gemerkt für den Moment des Abdockens.
    @State private var freeWidth: CGFloat = 600
    @State private var dragBase: CGSize?
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var isCompact: Bool { sizeClass == .compact }

    private static let bottomInset: CGFloat = 18
    private static let edgeInset: CGFloat = 12
    /// So nah am Rand dockt der Finger an.
    private static let dockZone: CGFloat = 44
    /// So weit über den Rand hinaus muss die Leiste geschoben werden.
    private static let dockOvershoot: CGFloat = 80
    /// So weit vom Rand weg dockt sie wieder ab.
    private static let undockDistance: CGFloat = 150
    /// Griff: Abstand zum Anfang der Leiste.
    private static let gripInset: CGFloat = 22

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let origin = proxy.frame(in: .global).origin
            let position = toolbarPosition(in: size)
            ZStack(alignment: .bottom) {
                bars
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { barsSize = $0 }
                    .offset(barsOffset(toolbar: position, in: size))

                InkToolbar(
                    editor: editor,
                    model: model,
                    isPDF: isPDF,
                    popoverEdge: popoverEdge(toolbar: position, in: size),
                    onPhoto: { purpose in
                        photoPurpose = purpose
                        // Erst muss das Auswahlfenster zu sein, sonst öffnet sich nichts.
                        Task {
                            try? await Task.sleep(for: .milliseconds(350))
                            showPhotos = true
                        }
                    },
                    onDrag: { value in
                        drag(value, location: CGPoint(x: value.location.x - origin.x, y: value.location.y - origin.y), in: size)
                    },
                    onDragEnd: { dragBase = nil },
                    onReset: {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            editor.setToolbarPlacement(dock: .free, offset: .zero)
                        }
                    })
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { new in
                        toolbarSize = new
                        if editor.toolbarDock == .free { freeWidth = new.width }
                    }
                    .offset(position)
            }
            .frame(width: size.width, height: size.height, alignment: .bottom)
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: editor.toolbarDock)
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: editor.tool)
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: editor.hasSelection)
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: editor.selectedElement?.id)
        }
        .onChange(of: editor.tool) { _, tool in
            // Anderes Werkzeug gewählt: Die angefangene Lernkarte ist abgebrochen.
            if tool != .lasso { editor.pendingCardFront = nil }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await load(item) }
        }
        .sheet(item: $cutout) { source in
            StickerCutoutSheet(source: source) { data in
                Task {
                    if let item = await model.saveSticker(data) {
                        editor.addImage(id: item.id, aspect: item.aspect, width: 170)
                    } else {
                        importFailed = true
                    }
                }
            }
        }
        .alert("Das Bild konnte nicht geladen werden.", isPresented: $importFailed) {
            Button("OK", role: .cancel) {}
        }
    }

    private func load(_ item: PhotosPickerItem) async {
        guard let raw = try? await item.loadTransferable(type: Data.self) else {
            importFailed = true
            return
        }
        switch photoPurpose {
        case .page:
            let prepared = await Task.detached(priority: .userInitiated) { ImageCutout.preparedPhoto(raw) }.value
            if let prepared, let id = await model.addImage(prepared.data) {
                editor.addImage(id: id, aspect: prepared.aspect, width: 320)
            } else {
                importFailed = true
            }
        case .sticker:
            let prepared = await Task.detached(priority: .userInitiated) { ImageCutout.preparedSticker(raw) }.value
            if let prepared {
                cutout = CutoutSource(data: prepared)
            } else {
                importFailed = true
            }
        }
    }

    /// Auf welcher Seite der Pfeil des Auswahlfensters sitzt. Das Fenster selbst
    /// öffnet sich zur anderen Seite, also dorthin, wo Platz ist.
    private func popoverEdge(toolbar: CGSize, in size: CGSize) -> Edge {
        switch editor.toolbarDock {
        case .left where !isCompact: .leading
        case .right where !isCompact: .trailing
        case .left, .right, .free:
            // `toolbar.height` ist negativ: Abstand vom unteren Rand.
            size.height + toolbar.height - toolbarSize.height / 2 < size.height / 2 ? .top : .bottom
        }
    }

    @ViewBuilder
    private var bars: some View {
        VStack(spacing: 10) {
            if let session = editor.searchSession {
                PDFSearchBar(editor: editor, session: session, onList: onShowSearch)
            }
            if editor.selectedPDFText != nil {
                PDFTextBar(editor: editor)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if editor.tool == .pdfText, editor.selectedPDFText == nil {
                hint("Über den Text fahren, um ihn auszuwählen", systemImage: "text.cursor")
            }
            if let element = editor.selectedElement {
                // Auf dem iPhone ist die Leiste breiter als der Bildschirm.
                ScrollView(.horizontal, showsIndicators: false) {
                    ElementBar(editor: editor, element: element)
                        .padding(.horizontal, 8)
                }
                .frame(maxWidth: barsMaxWidth)
                .fixedSize(horizontal: !isCompact, vertical: true)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if editor.hasSelection {
                SelectionBar(editor: editor, onMakeCard: onMakeCard)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if editor.tool == .pipette {
                hint("Tippe auf eine Linie, um ihre Farbe zu übernehmen", systemImage: "eyedropper")
            }
            if editor.tool == .elements, editor.selectedElement == nil {
                hint("Tippe auf die Seite, um zu schreiben · Text und Sticker direkt ziehen", systemImage: "textformat")
            }
            if editor.pendingCardFront != nil, !editor.hasSelection {
                hint("Kreise jetzt die Rückseite der Lernkarte ein", systemImage: "rectangle.on.rectangle")
            }
            if editor.tool == .laser {
                hint("Laser: zeigen, ohne zu schreiben. Zum Blättern ein anderes Werkzeug wählen.", systemImage: "wand.and.rays")
            }
        }
    }

    private var barsMaxWidth: CGFloat? { isCompact ? .infinity : nil }

    private func hint(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.footnote.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .esroGlass(in: Capsule())
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: Position

    private func freeRangeX(in size: CGSize) -> CGFloat {
        max(0, (size.width - toolbarSize.width) / 2 - 8)
    }

    private func clampedFree(_ offset: CGSize, in size: CGSize) -> CGSize {
        let rangeX = freeRangeX(in: size)
        let rangeY = max(0, size.height - toolbarSize.height - Self.bottomInset - 8)
        return CGSize(
            width: min(rangeX, max(-rangeX, offset.width)),
            height: max(-rangeY, min(0, offset.height)))
    }

    private func toolbarPosition(in size: CGSize) -> CGSize {
        // Auf dem iPhone ist kein Platz zum Verschieben: immer unten, zum Wischen.
        if isCompact { return CGSize(width: 0, height: -Self.bottomInset) }
        let offset = editor.toolbarOffset
        switch editor.toolbarDock {
        case .free:
            let free = clampedFree(offset, in: size)
            return CGSize(width: free.width, height: free.height - Self.bottomInset)
        case .left, .right:
            let side = max(0, (size.width - toolbarSize.width) / 2 - Self.edgeInset)
            let rangeY = max(8, size.height - toolbarSize.height - 8)
            return CGSize(
                width: editor.toolbarDock == .left ? -side : side,
                height: max(-rangeY, min(-8, offset.height)))
        }
    }

    private func barsOffset(toolbar: CGSize, in size: CGSize) -> CGSize {
        guard isCompact || editor.toolbarDock == .free else {
            return CGSize(width: 0, height: -Self.bottomInset) // unten in der Mitte
        }
        let range = max(0, (size.width - barsSize.width) / 2 - 8)
        return CGSize(
            width: min(range, max(-range, toolbar.width)),
            height: toolbar.height - toolbarSize.height - 10)
    }

    // MARK: Ziehen

    private func drag(_ value: DragGesture.Value, location: CGPoint, in size: CGSize) {
        switch editor.toolbarDock {
        case .free:
            let base = dragBase ?? clampedFree(editor.toolbarOffset, in: size)
            dragBase = base
            let raw = CGSize(width: base.width + value.translation.width, height: base.height + value.translation.height)
            let overshoot = abs(raw.width) - freeRangeX(in: size)
            let atEdge = location.x < Self.dockZone || location.x > size.width - Self.dockZone
            if atEdge || overshoot > Self.dockOvershoot {
                let dock: ToolbarDock = atEdge
                    ? (location.x < size.width / 2 ? .left : .right)
                    : (raw.width < 0 ? .left : .right)
                dragBase = nil
                editor.setToolbarPlacement(dock: dock, offset: CGSize(width: 0, height: dockedY(finger: location.y, in: size)))
            } else {
                editor.setToolbarOffset(raw)
            }
        case .left, .right:
            let distance = editor.toolbarDock == .left ? location.x : size.width - location.x
            if distance > Self.undockDistance {
                // Griff unter dem Finger lassen, Leiste wieder waagerecht.
                let new = CGSize(
                    width: location.x - Self.gripInset + freeWidth / 2 - size.width / 2,
                    height: location.y + 27 + Self.bottomInset - size.height)
                dragBase = CGSize(width: new.width - value.translation.width, height: new.height - value.translation.height)
                editor.setToolbarPlacement(dock: .free, offset: new)
            } else {
                editor.setToolbarOffset(CGSize(width: 0, height: dockedY(finger: location.y, in: size)))
            }
        }
    }

    /// Senkrecht liegt der Griff oben: Der Finger hält ihn, der Rest hängt darunter.
    private func dockedY(finger: CGFloat, in size: CGSize) -> CGFloat {
        finger + toolbarSize.height - Self.gripInset - size.height
    }
}

/// Stift und Radierer nebeneinander. Nochmals antippen öffnet die Einstellungen.
struct InkToolbar: View {
    let editor: InkEditorModel
    let model: LibraryModel
    let isPDF: Bool
    let popoverEdge: Edge
    let onPhoto: (PhotoPurpose) -> Void
    let onDrag: (DragGesture.Value) -> Void
    let onDragEnd: () -> Void
    let onReset: () -> Void

    @State private var showPenOptions = false
    @State private var showEraserOptions = false
    @State private var showStickers = false

    @Environment(\.horizontalSizeClass) private var sizeClass

    private var isCompact: Bool { sizeClass == .compact }
    private var isVertical: Bool { editor.toolbarDock != .free && !isCompact }

    var body: some View {
        let layout = isVertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        Group {
            if isCompact {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) { tools }
                }
            } else {
                layout {
                    grip
                    tools
                }
            }
        }
        .padding(.horizontal, isVertical ? 5 : 10)
        .padding(.vertical, 5)
        .esroGlass(in: Capsule())
        .padding(.horizontal, isCompact ? 8 : 0)
        .sensoryFeedback(.selection, trigger: editor.tool)
        .sensoryFeedback(.impact(weight: .medium), trigger: editor.toolbarDock)
    }

    @ViewBuilder
    private var tools: some View {
            toolButton("Stift", selected: editor.isPen) {
                if editor.isPen { showPenOptions = true } else { editor.selectPen(editor.lastPen) }
            } label: {
                ToolIcon(kind: .pen(editor.lastPen), ink: editor.color.swiftUIColor)
            }
            .popover(isPresented: $showPenOptions, arrowEdge: popoverEdge) {
                PenOptionsView(editor: editor)
            }

            toolButton("Radierer", selected: editor.isEraser) {
                if editor.isEraser { showEraserOptions = true } else { editor.selectEraser(partial: editor.lastEraserPartial) }
            } label: {
                ToolIcon(kind: editor.lastEraserPartial ? .pointEraser : .eraser)
            }
            .popover(isPresented: $showEraserOptions, arrowEdge: popoverEdge) {
                EraserOptionsView(editor: editor)
            }

            toolButton("Lasso", selected: editor.tool == .lasso) {
                editor.selectLasso()
            } label: {
                ToolIcon(kind: .lasso)
            }

            toolButton("Text", selected: editor.tool == .elements) {
                editor.selectTextTool()
            } label: {
                Image(systemName: "textformat")
                    .font(.system(size: 19, weight: .medium))
            }

            if isPDF {
                toolButton("Text auswählen", selected: editor.tool == .pdfText) {
                    editor.selectPDFText()
                } label: {
                    Image(systemName: "text.cursor")
                        .font(.system(size: 19, weight: .medium))
                }
            }

            toolButton("Einfügen", selected: false) {
                showStickers = true
            } label: {
                Image(systemName: "face.smiling")
                    .font(.system(size: 21))
            }
            .popover(isPresented: $showStickers, arrowEdge: popoverEdge) {
                InsertPicker(
                    model: model,
                    onPhoto: { purpose in
                        showStickers = false
                        onPhoto(purpose)
                    },
                    onNote: {
                        showStickers = false
                        editor.addNote()
                    },
                    onEmoji: { sticker in
                        showStickers = false
                        editor.addSticker(sticker)
                    },
                    onOwnSticker: { item in
                        showStickers = false
                        editor.addImage(id: item.id, aspect: item.aspect, width: 170)
                    })
            }

            toolButton("Lineal", selected: editor.ruler != nil) {
                editor.toggleRuler()
            } label: {
                Image(systemName: "ruler")
                    .font(.system(size: 19, weight: .medium))
            }

            toolButton("Laser", selected: editor.tool == .laser) {
                editor.selectLaser()
            } label: {
                Image(systemName: "wand.and.rays")
                    .font(.system(size: 19, weight: .medium))
            }

            divider

            // Senkrecht und mit Tastatur wird es eng; die Textfarbe steht dann in der Textleiste.
            if !isVertical || editor.selectedElement == nil {
                colorTools
            }
    }

    @ViewBuilder
    private var colorTools: some View {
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

    /// Griff zum Verschieben. Zweimal tippen bringt die Leiste zurück nach unten.
    private var grip: some View {
        Image(systemName: "circle.grid.2x3.fill")
            .font(.system(size: 11))
            .rotationEffect(isVertical ? .degrees(90) : .zero)
            .foregroundStyle(.secondary)
            .frame(width: isVertical ? 44 : 26, height: isVertical ? 26 : 44)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { onDrag($0) }
                    .onEnded { _ in onDragEnd() })
            .onTapGesture(count: 2, perform: onReset)
            .accessibilityLabel("Leiste verschieben")
    }

    private var customColor: Binding<Color> {
        Binding(
            get: { editor.color.swiftUIColor },
            set: { editor.selectColor(InkColor($0)) })
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.25))
            .frame(width: isVertical ? 28 : 1, height: isVertical ? 1 : 28)
            .padding(isVertical ? .vertical : .horizontal, 4)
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

            Toggle(isOn: Binding(get: { editor.recognizeShapes }, set: { editor.setRecognizeShapes($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Formen erkennen")
                    Text("Am Ende des Strichs kurz halten → gerade Linie, Kreis, Rechteck, Dreieck")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Esro.indigo)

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
    case lasso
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

        case .lasso:
            dashed.addEllipse(in: CGRect(x: 3.5, y: 3.5, width: 17, height: 11.5))
            upright.move(to: CGPoint(x: 9.5, y: 14.6))
            upright.addQuadCurve(to: CGPoint(x: 8, y: 20.5), control: CGPoint(x: 6.6, y: 17))
            upright.addEllipse(in: CGRect(x: 7, y: 19.6, width: 2.2, height: 2.2))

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

// MARK: - Obere Leiste

/// Leiste oben im Notizbuch: zurück, Titel mit Seite, Timer, Rückgängig, +, mehr.
struct EditorTopBar: View {
    let title: String
    let pageLabel: String
    let editor: InkEditorModel
    let model: LibraryModel
    let notebookID: UUID
    let onSelectNotebook: (UUID) -> Void
    let onCloseNotebook: (UUID) -> Void
    let canDeletePage: Bool
    let onBack: () -> Void
    let onShowPages: () -> Void
    let onShowIndex: () -> Void
    let currentPage: Page?
    let onToggleBookmark: (Page) -> Void
    let onNameSection: (Page) -> Void
    let onExport: () -> Void
    let canSearch: Bool
    let onSearch: () -> Void
    let canSplit: Bool
    let isSplit: Bool
    let onToggleSplit: () -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    let onAddPage: () -> Void
    let onAddPageAtEnd: () -> Void
    let onDeletePage: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.body.weight(.semibold))
                    if !isCompact { Text("Bibliothek") }
                }
                .foregroundStyle(Esro.indigo)
                .padding(.horizontal, 10)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle()) // auch neben dem Pfeil antippbar
            }
            .accessibilityLabel("Zurück zur Bibliothek")
            .buttonStyle(.plain)

            Button(action: onShowPages) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title.isEmpty ? "Ohne Titel" : title)
                        .font(.headline)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Image(systemName: "square.grid.2x2")
                        Text(pageLabel).monospacedDigit()
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Seitenübersicht")

            if isCompact {
                Spacer(minLength: 4)
            } else {
                NotebookTabStrip(
                    model: model,
                    activeID: notebookID,
                    onSelect: onSelectNotebook,
                    onClose: onCloseNotebook)

                StudyTimerView(timer: StudyTimer.shared)
            }

            if model.live.hasPeers {
                LiveButton(model: model)
            }

            barButton("Rückgängig", systemImage: "arrow.uturn.backward") { editor.undo() }
                .disabled(!editor.canUndo)
            barButton("Wiederholen", systemImage: "arrow.uturn.forward") { editor.redo() }
                .disabled(!editor.canRedo)
            if !isCompact, let currentPage, canDeletePage {
                barButton(
                    currentPage.isBookmarked ? "Lesezeichen entfernen" : "Lesezeichen setzen",
                    systemImage: currentPage.isBookmarked ? "bookmark.fill" : "bookmark"
                ) {
                    onToggleBookmark(currentPage)
                }
                .foregroundStyle(currentPage.isBookmarked ? Esro.indigo : Color.primary)
            }
            if canSearch {
                barButton("In der PDF suchen", systemImage: "magnifyingglass", action: onSearch)
            }
            if !isCompact {
                barButton("Neue Seite", systemImage: "plus", action: onAddPage)
            }
            if canSplit {
                barButton(
                    isSplit ? "Zweite Hälfte schließen" : "Seite an Seite",
                    systemImage: isSplit ? "rectangle.split.2x1.fill" : "rectangle.split.2x1",
                    action: onToggleSplit)
            }

            Menu {
                Button("Neue Seite danach", systemImage: "doc.badge.plus", action: onAddPage)
                Button("Neue Seite am Ende", systemImage: "plus.rectangle.on.rectangle", action: onAddPageAtEnd)
                Button("Seitenübersicht", systemImage: "square.grid.2x2", action: onShowPages)
                Button("Inhalt und Lesezeichen", systemImage: "list.bullet", action: onShowIndex)
                if isCompact, let currentPage, canDeletePage {
                    Button(currentPage.isBookmarked ? "Lesezeichen entfernen" : "Lesezeichen setzen", systemImage: "bookmark") {
                        onToggleBookmark(currentPage)
                    }
                }
                if let currentPage, canDeletePage {
                    Button("Kapitel benennen …", systemImage: "textformat") { onNameSection(currentPage) }
                }
                Button("Als PDF exportieren …", systemImage: "doc.richtext", action: onExport)
                Divider()
                Button("Diese Seite löschen", systemImage: "trash", role: .destructive, action: onDeletePage)
                    .disabled(!canDeletePage)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 40, height: 40)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .esroGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var isCompact: Bool { sizeClass == .compact }

    private func barButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Aktionen für die Lasso-Auswahl. Farbe: einfach eine Farbe in der
/// Werkzeugleiste antippen.
struct SelectionBar: View {
    let editor: InkEditorModel
    let onMakeCard: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text("Auswahl")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
            action(
                editor.pendingCardFront == nil ? "Lernkarte" : "Als Rückseite",
                systemImage: "rectangle.on.rectangle",
                action: onMakeCard)
            action("Duplizieren", systemImage: "plus.square.on.square") { editor.duplicateSelection() }
            action("Löschen", systemImage: "trash", role: .destructive) { editor.deleteSelection() }
            action("Fertig", systemImage: "checkmark") { editor.clearSelection() }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .esroGlass(in: Capsule())
    }

    private func action(_ title: String, systemImage: String, role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            Label(title, systemImage: systemImage)
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .foregroundStyle(role == .destructive ? Color.red : Color.primary)
    }
}

/// Ruhiger Hintergrund hinter den Seiten.
struct EditorBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        (colorScheme == .dark ? Color(hex: 0x15161B) : Color(hex: 0xEDEEF1))
            .ignoresSafeArea()
    }
}

