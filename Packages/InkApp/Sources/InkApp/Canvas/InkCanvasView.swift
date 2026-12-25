import InkCore
import SwiftUI
import UIKit

enum CanvasTool: Equatable {
    case pen(PenKind)
    case eraser(partial: Bool)
    /// Farbe von einer Linie auf der Seite aufnehmen.
    case pipette
    /// Striche einkreisen, dann verschieben, skalieren, drehen.
    case lasso
    /// Textblasen und Sticker: Tippen legt an oder wählt aus (auch mit dem Finger).
    case elements
    /// Zeigen: Die Spur verblasst von selbst und wird nicht gespeichert.
    case laser
    /// Text einer PDF-Seite auswählen (auch mit dem Finger).
    case pdfText
}

/// Die Zeichenfläche einer Seite (Größe = Seite in Punkten).
///
/// - Fertige Striche zeichnet `draw(_:)` als Vektorpfade (zwischengespeichert).
/// - Der Strich, der gerade entsteht, liegt in einer eigenen Ebene
///   (`liveLayer`) und wird bei jeder Stiftbewegung neu berechnet – inklusive
///   der Punkte, die iOS vorhersagt. Das lässt die Tinte "am Stift kleben".
/// - Zeichnen nur mit dem Apple Pencil (außer Finger-Zeichnen ist an).
final class InkCanvasView: UIView {
    var tool: CanvasTool = .pen(.ballpoint) {
        didSet {
            guard tool != oldValue else { return }
            cancelGesture()
            if tool != .lasso { clearSelection() }
            if tool != .elements { deselectElement() }
            if tool != .pdfText { clearTextSelection() }
        }
    }
    /// Stift kurz halten → gerade Linie, Kreis, Rechteck, Dreieck.
    var recognizesShapes = true
    var penColor: InkColor = .ink
    var penSettings = PenSettings.defaults(for: .ballpoint)
    /// Radius des Radierers in Punkten.
    var eraserRadius: Double = 10
    var allowsFingerDrawing = false
    /// Papier der Seite. `nil` = Deckblatt: durchsichtig, das Cover liegt darunter.
    var paper: PaperSpec? = .default {
        didSet {
            guard paper != oldValue else { return }
            isOpaque = paper != nil
            backgroundColor = paper == nil ? .clear : UIColor(InkColor(rgba: (paper ?? .default).color.rgba).swiftUIColor)
            setNeedsDisplay()
        }
    }
    /// Wird nach jeder abgeschlossenen Änderung aufgerufen.
    var onChange: (@MainActor (InkDocument) -> Void)?
    /// Pipette: aufgenommene Farbe (`nil` = dort war keine Linie).
    var onPickColor: (@MainActor (InkColor?) -> Void)?
    /// Lasso: ob gerade etwas ausgewählt ist.
    var onSelectionChange: (@MainActor (Bool) -> Void)?
    /// Das ausgewählte Element (`nil` = keines), auch nach jeder Änderung.
    var onElementChange: (@MainActor (PageElement?) -> Void)?
    /// Aussehen neuer Textblasen.
    var newTextStyle = PageElement()
    /// Das Lineal dieser Seite (`nil` = ausgeblendet).
    var ruler: Ruler? {
        didSet {
            guard ruler != oldValue else { return }
            updateRulerView()
        }
    }
    var onRulerChange: (@MainActor (Ruler) -> Void)?
    /// Die Seite wurde berührt: Bei „Seite an Seite“ wird ihre Hälfte die aktive.
    var onActivate: (@MainActor () -> Void)?
    /// Der entstehende Strich, gedrosselt, für andere Geräte.
    var onLiveStroke: (@MainActor (Stroke) -> Void)?
    /// PDF-Seite: Hier lässt sich Text auswählen.
    var textSelector: PDFTextSelector?
    /// Ausgewählter PDF-Text (`nil` = keiner).
    var onTextSelection: (@MainActor (String?) -> Void)?

    private(set) var document = InkDocument()
    private var pathCache: [UUID: CGPath] = [:]
    private let liveLayer = CAShapeLayer()
    private let eraserRing = CAShapeLayer()

    private var activeTouch: UITouch?
    private var startTime: TimeInterval = 0
    private var samples: [StrokeSample] = []
    private var lastEraserPoint: InkPoint?
    private var erasedInThisGesture = false
    private var zoomHint: CGFloat = 1

    // Formerkennung
    private var holdTimer: Timer?
    private var holdAnchor: InkPoint?
    private var snappedToShape = false

    // Lasso
    private enum LassoDrag {
        case drawing
        case moving(start: InkPoint)
        case scaling(anchor: InkPoint, startDistance: Double)
        case rotating(center: InkPoint, startAngle: Double)
    }
    private let lassoLayer = CAShapeLayer()
    private let selectionLayer = CAShapeLayer()
    private let handleLayer = CAShapeLayer()
    private var lassoPoints: [InkPoint] = []
    private var lassoDrag: LassoDrag?
    private var liveTransform = InkTransform.identity
    private(set) var selection: Set<UUID> = []
    private var selectionBounds: InkRect?

    // Textblasen und Sticker
    private(set) var selectedElementID: UUID?
    private var elementOverlay: PageElementOverlay?
    private var isNewElement = false
    /// Änderungen über die Leiste ergeben pro Auswahl EINEN Rückgängig-Schritt.
    private var styleUndoArmed = false
    /// Der Finger zieht gerade ein Element, das er direkt angefasst hat.
    private var isDraggingElement = false

    // Laser
    private let laserLayer = CAShapeLayer()
    private var laserTrail: [(point: CGPoint, time: CFTimeInterval)] = []
    private var laserLink: CADisplayLink?

    // PDF: Auswahl und Suchtreffer
    private let textSelectionLayer = CAShapeLayer()
    private let searchLayer = CAShapeLayer()
    private let searchCurrentLayer = CAShapeLayer()

    // Live
    private let remoteLiveLayer = CAShapeLayer()
    private var lastLiveSend: TimeInterval = 0
    private var remoteLiveGeneration = 0

    // Lineal
    private var rulerView: PageRulerView?
    /// Der Strich läuft an dieser Kante entlang (siehe `Ruler.snapEdge`).
    private var rulerEdge: Double?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        isMultipleTouchEnabled = true // sonst schluckt die aufgelegte Hand den Stift
        backgroundColor = UIColor(Esro.paper)
        layer.addSublayer(liveLayer)
        eraserRing.fillColor = UIColor.black.withAlphaComponent(0.04).cgColor
        eraserRing.strokeColor = UIColor.black.withAlphaComponent(0.35).cgColor
        eraserRing.lineWidth = 1
        layer.addSublayer(eraserRing)

        for dashed in [lassoLayer, selectionLayer] {
            dashed.fillColor = UIColor(Esro.indigo).withAlphaComponent(0.05).cgColor
            dashed.strokeColor = UIColor(Esro.indigo).cgColor
            dashed.lineDashPattern = [6, 4]
            layer.addSublayer(dashed)
        }
        handleLayer.fillColor = UIColor.white.cgColor
        handleLayer.strokeColor = UIColor(Esro.indigo).cgColor
        layer.addSublayer(handleLayer)

        laserLayer.fillColor = nil
        laserLayer.strokeColor = UIColor.systemRed.cgColor
        laserLayer.lineCap = .round
        laserLayer.lineJoin = .round
        laserLayer.shadowColor = UIColor.systemRed.cgColor
        laserLayer.shadowOpacity = 0.9
        laserLayer.shadowRadius = 6
        laserLayer.shadowOffset = .zero
        layer.addSublayer(laserLayer)
        layer.addSublayer(remoteLiveLayer)
        searchLayer.fillColor = UIColor.systemYellow.withAlphaComponent(0.28).cgColor
        searchCurrentLayer.fillColor = UIColor.systemOrange.withAlphaComponent(0.45).cgColor
        textSelectionLayer.fillColor = UIColor(Esro.indigo).withAlphaComponent(0.28).cgColor
        for overlay in [searchLayer, searchCurrentLayer, textSelectionLayer] {
            layer.addSublayer(overlay)
        }

        NotificationCenter.default.addObserver(
            self, selector: #selector(imageArrived), name: .pageImageArrived, object: nil)
    }

    @objc private func imageArrived() {
        setNeedsDisplay()
        elementOverlay?.setNeedsDisplay()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) wird nicht benutzt")
    }

    // MARK: Öffentlich

    func load(_ content: PageContent) {
        cancelGesture()
        clearSelection()
        deselectElement()
        document = InkDocument(content: content)
        pathCache = [:]
        setNeedsDisplay()
    }

    func undo() {
        document.undo()
        historyChanged()
    }

    func redo() {
        document.redo()
        historyChanged()
    }

    /// Striche, die gerade auf der Seite sind (für Vorschaubilder).
    var strokes: [Stroke] { document.strokes }

    /// Schärfe an den Zoom anpassen (höchstens 3-fach, sonst wird der Speicher knapp).
    func updateResolution(zoom: CGFloat) {
        let scale = traitCollection.displayScale * min(max(zoom, 1), 3)
        guard abs(contentScaleFactor - scale) > 0.01 else { return }
        zoomHint = max(zoom, 0.3)
        contentScaleFactor = scale
        for sub in [liveLayer, eraserRing, lassoLayer, selectionLayer, handleLayer, laserLayer, remoteLiveLayer, textSelectionLayer, searchLayer, searchCurrentLayer] {
            sub.contentsScale = scale
        }
        elementOverlay?.contentScaleFactor = scale
        elementOverlay?.zoom = zoomHint
        rulerView?.contentScaleFactor = scale
        updateSelectionLayer()
        setNeedsDisplay()
    }

    // MARK: Auswahl (Lasso)

    func deleteSelection() {
        guard !selection.isEmpty else { return }
        document.remove(ids: selection)
        clearSelection()
        setNeedsDisplay()
        onChange?(document)
    }

    func duplicateSelection() {
        guard !selection.isEmpty else { return }
        let copies = document.strokes.filter { selection.contains($0.id) }.map { stroke -> Stroke in
            var copy = stroke.transformed(.translation(18, 18))
            copy.id = UUID()
            return copy
        }
        document.checkpoint()
        document.mutate { $0 += copies }
        setSelection(Set(copies.map(\.id)))
        setNeedsDisplay()
        onChange?(document)
    }

    func recolorSelection(_ color: InkColor) {
        guard !selection.isEmpty else { return }
        let ids = selection
        document.checkpoint()
        document.mutate { strokes in
            for i in strokes.indices where ids.contains(strokes[i].id) {
                strokes[i].color = color
            }
        }
        setNeedsDisplay()
        onChange?(document)
    }

    /// Die Auswahl als Bild, für Lernkarten. Hintergrund in der Farbe des Papiers,
    /// damit auch helle Schrift auf dunklem Papier lesbar bleibt.
    func selectionImage() -> Data? {
        guard let box = selectionBounds, box.width > 0 || box.height > 0 else { return nil }
        let margin = 12.0
        let size = CGSize(width: box.width + 2 * margin, height: box.height + 2 * margin)
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(3, 2400 / max(1, max(size.width, size.height)))
        format.opaque = true
        let background = paper.map { InkRenderer.cgColor(InkColor(rgba: $0.color.rgba)) } ?? UIColor.white.cgColor
        let chosen = document.strokes.filter { selection.contains($0.id) }
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let ctx = context.cgContext
            ctx.setFillColor(background)
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.translateBy(x: margin - box.minX, y: margin - box.minY)
            for stroke in chosen {
                InkRenderer.fill(InkRenderer.path(for: stroke), stroke: stroke, in: ctx)
            }
        }
        return image.pngData()
    }

    /// Zeichnung der Kartenseite als Bild. Mit Hintergrund: die ganze Fläche, das Bild
    /// wie im Fenster eingepasst. Ohne: durchsichtig und auf die Zeichnung zugeschnitten.
    func drawingImage(over background: UIImage?) -> Data? {
        let strokes = document.strokes
        guard !strokes.isEmpty, bounds.width > 0, bounds.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        var area = bounds
        if background == nil {
            let first = strokes[0].bounds
            let box = strokes.dropFirst().reduce(first) { $0.union($1.bounds) }
            area = CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height)
                .insetBy(dx: -14, dy: -14)
        }
        format.scale = min(3, 2400 / max(1, max(area.width, area.height)))
        let pageBounds = bounds
        let image = UIGraphicsImageRenderer(size: area.size, format: format).image { context in
            let ctx = context.cgContext
            ctx.translateBy(x: -area.minX, y: -area.minY)
            if let background, background.size.width > 0, background.size.height > 0 {
                let fit = min(pageBounds.width / background.size.width, pageBounds.height / background.size.height)
                let size = CGSize(width: background.size.width * fit, height: background.size.height * fit)
                background.draw(in: CGRect(
                    x: (pageBounds.width - size.width) / 2,
                    y: (pageBounds.height - size.height) / 2,
                    width: size.width, height: size.height))
            }
            for stroke in strokes {
                InkRenderer.fill(InkRenderer.path(for: stroke), stroke: stroke, in: ctx)
            }
        }
        return image.pngData()
    }

    func clearSelection() {
        guard !selection.isEmpty || selectionBounds != nil else { return }
        setSelection([])
    }

    private func setSelection(_ ids: Set<UUID>) {
        selection = ids
        liveTransform = .identity
        let selected = document.strokes.filter { ids.contains($0.id) }
        selectionBounds = selected.dropFirst().reduce(selected.first?.bounds) { $0?.union($1.bounds) }
        updateSelectionLayer()
        onSelectionChange?(!ids.isEmpty)
    }

    /// Gestrichelter Rahmen um die Auswahl, Griff unten rechts (Größe)
    /// und Kreis darüber (Drehen). Folgt der Bewegung beim Ziehen.
    private func updateSelectionLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let box = selectionBounds else {
            selectionLayer.path = nil
            handleLayer.path = nil
            return
        }
        let corners = [InkPoint(box.minX, box.minY), InkPoint(box.maxX, box.minY),
                       InkPoint(box.maxX, box.maxY), InkPoint(box.minX, box.maxY)].map(liveTransform.apply)
        let frame = CGMutablePath()
        frame.addLines(between: corners.map { CGPoint(x: $0.x, y: $0.y) })
        frame.closeSubpath()
        selectionLayer.path = frame
        selectionLayer.lineWidth = 1.4 / zoomHint
        selectionLayer.lineDashPattern = [NSNumber(value: 6 / zoomHint), NSNumber(value: 4 / zoomHint)]

        let r = 7 / zoomHint
        let handles = CGMutablePath()
        let scale = liveTransform.apply(scaleHandle(box))
        handles.addEllipse(in: CGRect(x: scale.x - r, y: scale.y - r, width: 2 * r, height: 2 * r))
        let rotate = liveTransform.apply(rotateHandle(box))
        let topCenter = liveTransform.apply(InkPoint(box.center.x, box.minY))
        handles.move(to: CGPoint(x: topCenter.x, y: topCenter.y))
        handles.addLine(to: CGPoint(x: rotate.x, y: rotate.y))
        handles.addEllipse(in: CGRect(x: rotate.x - r, y: rotate.y - r, width: 2 * r, height: 2 * r))
        handleLayer.path = handles
        handleLayer.lineWidth = 1.6 / zoomHint
    }

    private func scaleHandle(_ box: InkRect) -> InkPoint { InkPoint(box.maxX, box.maxY) }
    private func rotateHandle(_ box: InkRect) -> InkPoint { InkPoint(box.center.x, box.minY - 28 / zoomHint) }

    // MARK: Textblasen und Sticker

    private func findElement(_ id: UUID?) -> PageElement? {
        document.elements.first { $0.id == id }
    }

    private func store(_ element: PageElement) {
        document.mutateElements { list in
            if let index = list.firstIndex(where: { $0.id == element.id }) { list[index] = element }
        }
    }

    private func topElement(at point: InkPoint) -> PageElement? {
        document.elements.last { ElementStyle.contains($0, point: point) }
    }

    /// Gehört das Wischen hier dem Werkzeug statt dem Blättern?
    func hasElementForFinger(at point: CGPoint) -> Bool {
        if tool == .laser || (tool == .pdfText && textSelector != nil) { return true }
        return tool == .elements && topElement(at: InkPoint(point.x, point.y)) != nil
    }

    /// Neues Bild in der Mitte der Seite, gleich ausgewählt.
    func addImage(id: UUID, aspect: Double, width: Double) {
        deselectElement()
        let shown = min(width, Double(bounds.width) * 0.8)
        let element = PageElement(
            kind: .image, x: Double(bounds.midX), y: Double(bounds.midY),
            width: shown, imageID: id, aspect: aspect)
        document.checkpoint()
        document.mutateElements { $0.append(element) }
        selectElement(element.id)
        onChange?(document)
    }

    /// Neue Haftnotiz in der Mitte der Seite, gleich zum Schreiben bereit.
    func addNote(text: String = "") {
        deselectElement()
        let element = PageElement(
            kind: .note, text: text, x: Double(bounds.midX), y: Double(bounds.midY),
            width: 190, font: "sf-rounded", size: 17)
        document.checkpoint()
        document.mutateElements { $0.append(element) }
        selectElement(element.id)
        onChange?(document)
        guard text.isEmpty else { return } // mit Inhalt nur zeigen, nicht gleich Tastatur öffnen
        isNewElement = true
        elementOverlay?.beginEditing()
    }

    /// Neuer Sticker in der Mitte der Seite, gleich ausgewählt.
    func addSticker(_ sticker: String) {
        deselectElement()
        let element = PageElement(
            kind: .sticker, text: sticker,
            x: Double(bounds.midX), y: Double(bounds.midY), size: 72)
        document.checkpoint()
        document.mutateElements { $0.append(element) }
        selectElement(element.id)
        onChange?(document)
    }

    private func addText(at point: InkPoint) {
        var element = PageElement(kind: .text).withStyle(of: newTextStyle)
        element.width = min(newTextStyle.width, Double(bounds.width) - 16)
        let box = ElementStyle.size(of: element)
        // Linke obere Ecke dort, wo getippt wurde – aber ganz auf der Seite.
        element.x = min(Double(bounds.width) - Double(box.width) / 2, point.x + Double(box.width) / 2)
        element.y = min(Double(bounds.height) - Double(box.height) / 2, point.y + Double(box.height) / 2)
        document.checkpoint()
        document.mutateElements { $0.append(element) }
        selectElement(element.id)
        isNewElement = true
        elementOverlay?.beginEditing()
    }

    private func selectElement(_ id: UUID) {
        guard let element = findElement(id) else { return }
        deselectElement()
        selectedElementID = id
        styleUndoArmed = true
        let overlay = PageElementOverlay(element: element)
        overlay.contentScaleFactor = contentScaleFactor
        overlay.zoom = zoomHint
        overlay.onBeginChange = { [weak self] in
            guard let self, !self.isNewElement else { return }
            self.document.checkpoint()
        }
        overlay.onChange = { [weak self] changed, finished in
            guard let self else { return }
            self.store(changed)
            self.onElementChange?(changed)
            if finished { self.onChange?(self.document) }
        }
        addSubview(overlay)
        elementOverlay = overlay
        setNeedsDisplay()
        onElementChange?(element)
    }

    /// Auswahl beenden. Eine leere Textblase verschwindet dabei.
    func deselectElement() {
        guard let id = selectedElementID else { return }
        elementOverlay?.removeFromSuperview()
        elementOverlay = nil
        selectedElementID = nil
        if let element = findElement(id), element.kind == .text,
           element.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            document.mutateElements { $0.removeAll { $0.id == id } }
            if isNewElement { document.discardLastCheckpoint() }
            onChange?(document)
        }
        isNewElement = false
        setNeedsDisplay()
        onElementChange?(nil)
    }

    /// Änderung über die Leiste (Schrift, Farbe, Größe …).
    func updateSelectedElement(_ change: (inout PageElement) -> Void) {
        guard var element = findElement(selectedElementID) else { return }
        if styleUndoArmed, !isNewElement {
            document.checkpoint()
            styleUndoArmed = false
        }
        change(&element)
        store(element)
        elementOverlay?.update(element)
        onElementChange?(element)
        onChange?(document)
    }

    func deleteSelectedElement() {
        guard let id = selectedElementID else { return }
        elementOverlay?.removeFromSuperview()
        elementOverlay = nil
        selectedElementID = nil
        if !isNewElement { document.checkpoint() }
        isNewElement = false
        document.mutateElements { $0.removeAll { $0.id == id } }
        setNeedsDisplay()
        onElementChange?(nil)
        onChange?(document)
    }

    func duplicateSelectedElement() {
        guard var copy = findElement(selectedElementID) else { return }
        deselectElement()
        copy.id = UUID()
        copy.x = min(Double(bounds.width), copy.x + 18)
        copy.y = min(Double(bounds.height), copy.y + 18)
        document.checkpoint()
        document.mutateElements { $0.append(copy) }
        selectElement(copy.id)
        onChange?(document)
    }

    /// Getippt mit dem Text-Werkzeug neben ein Element: Auswahl beenden oder neuer Text.
    private func tappedWithElementTool(at point: InkPoint) {
        if selectedElementID != nil {
            deselectElement()
        } else {
            addText(at: point)
        }
    }

    // MARK: PDF-Text

    private func path(for rects: [CGRect]) -> CGPath {
        let path = CGMutablePath()
        for rect in rects {
            path.addRoundedRect(in: rect, cornerWidth: min(2, rect.width / 2), cornerHeight: min(2, rect.height / 2))
        }
        return path
    }

    private func setPath(_ rects: [CGRect], on target: CAShapeLayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        target.path = rects.isEmpty ? nil : path(for: rects)
        CATransaction.commit()
    }

    /// Suchtreffer auf dieser Seite zeigen; der aktuelle ist kräftiger.
    func showSearchHits(all: [CGRect], current: [CGRect]) {
        setPath(all, on: searchLayer)
        setPath(current, on: searchCurrentLayer)
    }

    func clearTextSelection() {
        textSelector?.clear()
        setPath([], on: textSelectionLayer)
        onTextSelection?(nil)
    }

    private func updateTextSelection() {
        setPath(textSelector?.rects ?? [], on: textSelectionLayer)
    }

    /// Auswahl als Textmarker-Striche: wird gespeichert, gesichert und mit exportiert.
    func highlightTextSelection(color: InkColor) {
        guard let rects = textSelector?.rects, !rects.isEmpty else { return }
        let strokes = rects.map { rect -> Stroke in
            let steps = max(2, Int(rect.width / 8))
            let samples = (0...steps).map { step in
                StrokeSample(Double(rect.minX) + Double(rect.width) * Double(step) / Double(steps), Double(rect.midY))
            }
            return Stroke(pen: .highlighter, color: color, width: max(4, Double(rect.height)), samples: samples)
        }
        document.checkpoint()
        document.mutate { $0 += strokes }
        clearTextSelection()
        setNeedsDisplay()
        onChange?(document)
    }

    // MARK: Laser

    private func addLaserPoints(_ touches: [UITouch]) {
        let now = CACurrentMediaTime()
        laserTrail += touches.map { (point: $0.preciseLocation(in: self), time: now) }
        laserLayer.lineWidth = 3.5 / zoomHint
        if laserLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(laserTick))
            link.add(to: .main, forMode: .common)
            laserLink = link
        }
        laserTick()
    }

    @objc private func laserTick() {
        let oldest = CACurrentMediaTime() - 0.9
        laserTrail.removeAll { $0.time < oldest }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = CGMutablePath()
        path.addLines(between: laserTrail.map(\.point))
        laserLayer.path = laserTrail.isEmpty ? nil : path
        CATransaction.commit()
        if laserTrail.isEmpty {
            laserLink?.invalidate()
            laserLink = nil
        }
    }

    // MARK: Lineal

    private func updateRulerView() {
        guard let ruler else {
            rulerView?.removeFromSuperview()
            rulerView = nil
            return
        }
        if let rulerView {
            rulerView.update(ruler)
            return
        }
        let view = PageRulerView(ruler: ruler)
        view.contentScaleFactor = contentScaleFactor
        view.onChange = { [weak self] changed in
            guard let self else { return }
            self.ruler = changed
            self.onRulerChange?(changed)
        }
        addSubview(view)
        rulerView = view
    }

    // MARK: Zeichnen

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        if let paper {
            PaperRenderer.draw(paper, in: ctx, size: bounds.size, dirty: rect)
        } else {
            ctx.clear(rect)
        }
        let dirty = InkRect(minX: rect.minX, minY: rect.minY, maxX: rect.maxX, maxY: rect.maxY)
        let moving = liveTransform != .identity
        let t = liveTransform
        for stroke in document.strokes {
            if moving, selection.contains(stroke.id) {
                // Ausgewählte Striche während des Ziehens verschoben zeichnen
                ctx.saveGState()
                ctx.concatenate(CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: t.tx, ty: t.ty))
                InkRenderer.fill(cachedPath(for: stroke), stroke: stroke, in: ctx)
                ctx.restoreGState()
            } else if stroke.bounds.intersects(dirty) {
                InkRenderer.fill(cachedPath(for: stroke), stroke: stroke, in: ctx)
            }
        }
        // Das ausgewählte Element zeichnet sein Rahmen selbst.
        for element in document.elements where element.id != selectedElementID {
            if ElementStyle.outerRect(of: element).intersects(rect) {
                ElementStyle.draw(element, in: ctx)
            }
        }
    }

    private func cachedPath(for stroke: Stroke) -> CGPath {
        if let cached = pathCache[stroke.id] { return cached }
        let path = InkRenderer.path(for: stroke)
        pathCache[stroke.id] = path
        return path
    }

    // MARK: Berührungen

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        onActivate?()
        guard activeTouch == nil,
              let touch = touches.first(where: { $0.type == .pencil || allowsFingerDrawing || tool == .pipette || tool == .elements || tool == .laser || tool == .pdfText })
        else { return }
        activeTouch = touch
        startTime = touch.timestamp
        switch tool {
        case .pen:
            snappedToShape = false
            rulerEdge = ruler?.snapEdge(for: location(of: touch))
            samples = [sample(from: touch)]
            holdAnchor = samples.first?.location
            restartHoldTimer()
            updateLiveStroke(predicted: [])
        case .lasso:
            beginLasso(at: location(of: touch))
        case .eraser:
            erasedInThisGesture = false
            let point = location(of: touch)
            lastEraserPoint = point
            erase(along: [point])
            showEraser(at: point)
        case .elements:
            // Direkt anfassen und ziehen, ohne vorher auszuwählen.
            if let hit = topElement(at: location(of: touch)) {
                selectElement(hit.id)
                isDraggingElement = true
                elementOverlay?.startDrag(touch, edits: false)
            }
        case .laser:
            addLaserPoints([touch])
        case .pdfText:
            textSelector?.begin(at: touch.location(in: self))
            updateTextSelection()
        case .pipette:
            break
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        let coalesced = event?.coalescedTouches(for: touch) ?? [touch]
        switch tool {
        case .pen:
            guard !snappedToShape else { return } // Form steht – weitere Bewegung ignorieren
            samples += coalesced.map { sample(from: $0) }
            if let last = samples.last?.location, let anchor = holdAnchor, last.distance(to: anchor) > 3 / zoomHint {
                holdAnchor = last
                restartHoldTimer()
            }
            updateLiveStroke(predicted: event?.predictedTouches(for: touch) ?? [])
        case .lasso:
            moveLasso(to: coalesced.map { location(of: $0) })
        case .eraser:
            let points = coalesced.map { location(of: $0) }
            guard let last = points.last else { return }
            erase(along: [lastEraserPoint ?? last] + points)
            lastEraserPoint = last
            showEraser(at: last)
        case .elements:
            if isDraggingElement { elementOverlay?.continueDrag(touch) }
        case .laser:
            addLaserPoints(coalesced)
        case .pdfText:
            textSelector?.extend(to: touch.location(in: self))
            updateTextSelection()
        case .pipette:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        switch tool {
        case .pen:
            if !snappedToShape, let final = event?.coalescedTouches(for: touch) {
                samples += final.map { sample(from: $0) }
            }
            commitStroke()
            rulerEdge = nil
        case .lasso:
            endLasso()
        case .eraser:
            finishErasing()
        case .pipette:
            pickColor(at: location(of: touch))
        case .elements:
            if isDraggingElement {
                isDraggingElement = false
                elementOverlay?.endDrag(touch, cancelled: false)
            } else {
                tappedWithElementTool(at: location(of: touch))
            }
        case .laser:
            break // Die Spur verblasst von selbst.
        case .pdfText:
            let text = textSelector?.text ?? ""
            onTextSelection?(text.isEmpty ? nil : text)
        }
        holdTimer?.invalidate()
        activeTouch = nil
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        if isDraggingElement {
            isDraggingElement = false
            elementOverlay?.endDrag(touch, cancelled: true)
        }
        cancelGesture()
    }

    // MARK: Stift

    private var currentPen: PenKind {
        if case .pen(let kind) = tool { return kind }
        return .ballpoint
    }

    private var currentWidth: Double {
        penSettings.widthPoints
    }

    private func sample(from touch: UITouch) -> StrokeSample {
        let p = touch.preciseLocation(in: self)
        let isPencil = touch.type == .pencil
        // Normaler Schreibdruck liegt bei etwa der Hälfte der Maximalkraft.
        let pressure: Double = isPencil && touch.maximumPossibleForce > 0
            ? min(1, Double(touch.force / (touch.maximumPossibleForce * 0.5)))
            : 0.5
        var point = InkPoint(p.x, p.y)
        if let rulerEdge, let ruler { point = ruler.project(point, ontoEdge: rulerEdge) }
        return StrokeSample(
            location: point,
            pressure: pressure,
            altitude: isPencil ? Double(touch.altitudeAngle) : .pi / 2,
            azimuth: isPencil ? Double(touch.azimuthAngle(in: self)) : 0,
            time: touch.timestamp - startTime)
    }

    private func location(of touch: UITouch) -> InkPoint {
        let p = touch.preciseLocation(in: self)
        return InkPoint(p.x, p.y)
    }

    private func updateLiveStroke(predicted: [UITouch]) {
        let all = snappedToShape ? samples : penSettings.prepared(samples + predicted.map { sample(from: $0) })
        let stroke = Stroke(pen: currentPen, color: penColor, width: currentWidth, samples: all)
        let style = currentPen.style
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        liveLayer.path = InkRenderer.path(for: stroke)
        liveLayer.fillColor = InkRenderer.cgColor(penColor, opacity: style.opacity)
        liveLayer.compositingFilter = style.multiplies ? "multiplyBlendMode" : nil
        CATransaction.commit()

        let now = CACurrentMediaTime()
        if let onLiveStroke, now - lastLiveSend > 0.12 {
            lastLiveSend = now
            onLiveStroke(stroke)
        }
    }

    // MARK: Live (Änderungen von einem anderen Gerät)

    /// Fertige Änderung übernehmen. Sie wird nicht gespeichert: Die verlässliche
    /// Fassung kommt über das Backup des anderen Geräts.
    func applyRemote(_ delta: PageDelta) {
        clearRemoteLiveStroke()
        let updated = delta.applied(to: document.content)
        document.mutate { $0 = updated.strokes }
        document.mutateElements { $0 = updated.elements }
        for stroke in delta.upsertedStrokes { pathCache[stroke.id] = nil }
        for id in delta.removedStrokes { pathCache[id] = nil }
        if let id = selectedElementID {
            if let element = findElement(id) {
                elementOverlay?.update(element)
            } else {
                elementOverlay?.removeFromSuperview()
                elementOverlay = nil
                selectedElementID = nil
                isNewElement = false
                onElementChange?(nil)
            }
        }
        setNeedsDisplay()
    }

    /// Strich zeigen, der auf dem anderen Gerät gerade entsteht.
    func showRemoteLiveStroke(_ stroke: Stroke) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        remoteLiveLayer.path = InkRenderer.path(for: stroke)
        remoteLiveLayer.fillColor = InkRenderer.cgColor(stroke.color, opacity: stroke.pen.style.opacity)
        CATransaction.commit()
        // Bricht die Verbindung ab, darf der halbe Strich nicht stehen bleiben.
        remoteLiveGeneration += 1
        let generation = remoteLiveGeneration
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.remoteLiveGeneration == generation else { return }
            self.clearRemoteLiveStroke()
        }
    }

    private func clearRemoteLiveStroke() {
        remoteLiveGeneration += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        remoteLiveLayer.path = nil
        CATransaction.commit()
    }

    private func commitStroke() {
        defer { samples = [] }
        guard !samples.isEmpty else {
            liveLayer.path = nil
            return
        }
        let finalSamples = snappedToShape ? samples : penSettings.prepared(samples)
        let stroke = Stroke(pen: currentPen, color: penColor, width: currentWidth, samples: finalSamples)
        document.add(stroke)
        pathCache[stroke.id] = InkRenderer.path(for: stroke)
        setNeedsDisplay(cgRect(stroke.bounds))
        // Erst im nächsten Durchlauf entfernen – dann ist der fertige Strich
        // schon gezeichnet und nichts flackert.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.activeTouch == nil else { return }
            self.liveLayer.path = nil
        }
        onChange?(document)
    }

    // MARK: Radierer

    private func erase(along path: [InkPoint]) {
        guard case .eraser(let partial) = tool else { return }
        let radius = eraserRadius
        let before = document.strokes
        var touched: [Stroke] = []
        var remaining: [Stroke] = []
        if partial {
            for stroke in before {
                if let pieces = Eraser.erase(stroke, along: path, radius: radius) {
                    touched.append(stroke)
                    remaining += pieces
                } else {
                    remaining.append(stroke)
                }
            }
        } else {
            let hit = Eraser.strokesHit(before, along: path, radius: radius)
            guard !hit.isEmpty else { return }
            touched = before.filter { hit.contains($0.id) }
            remaining = before.filter { !hit.contains($0.id) }
        }
        guard !touched.isEmpty else { return }
        if !erasedInThisGesture {
            document.checkpoint() // die ganze Radier-Geste ist ein Rückgängig-Schritt
            erasedInThisGesture = true
        }
        let result = remaining
        document.mutate { $0 = result }
        for stroke in touched {
            pathCache[stroke.id] = nil
            setNeedsDisplay(cgRect(stroke.bounds))
        }
    }

    private func showEraser(at point: InkPoint) {
        let r = eraserRadius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        eraserRing.path = CGPath(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r), transform: nil)
        CATransaction.commit()
    }

    private func finishErasing() {
        eraserRing.path = nil
        lastEraserPoint = nil
        if erasedInThisGesture {
            erasedInThisGesture = false
            onChange?(document)
        }
    }

    // MARK: Formerkennung

    private func restartHoldTimer() {
        holdTimer?.invalidate()
        guard recognizesShapes, rulerEdge == nil else { return } // am Lineal ist die Linie schon gerade
        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.snapToShape() }
        }
    }

    /// Stift steht still → Strich durch die erkannte Form ersetzen.
    private func snapToShape() {
        guard activeTouch != nil, case .pen = tool, !snappedToShape, samples.count >= 5,
              let shape = ShapeRecognizer.recognize(samples.map(\.location))
        else { return }
        let points = shape.points(spacing: 2)
        let pressure = samples.map(\.pressure).reduce(0, +) / Double(samples.count)
        let duration = samples.last?.time ?? 0.5
        let count = Double(max(1, points.count - 1))
        samples = points.enumerated().map { index, point in
            StrokeSample(location: point, pressure: pressure, time: duration * Double(index) / count)
        }
        snappedToShape = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        updateLiveStroke(predicted: [])
    }

    // MARK: Lasso-Gesten

    private func beginLasso(at point: InkPoint) {
        if let box = selectionBounds {
            let grab = 24 / zoomHint
            if point.distance(to: rotateHandle(box)) <= grab {
                let c = box.center
                lassoDrag = .rotating(center: c, startAngle: atan2(point.y - c.y, point.x - c.x))
                return
            }
            if point.distance(to: scaleHandle(box)) <= grab {
                let anchor = InkPoint(box.minX, box.minY)
                lassoDrag = .scaling(anchor: anchor, startDistance: max(1, point.distance(to: anchor)))
                return
            }
            if box.insetBy(-10 / zoomHint).contains(point) {
                lassoDrag = .moving(start: point)
                return
            }
            clearSelection()
        }
        lassoDrag = .drawing
        lassoPoints = [point]
    }

    private func moveLasso(to points: [InkPoint]) {
        guard let drag = lassoDrag, let point = points.last else { return }
        switch drag {
        case .drawing:
            lassoPoints += points
            let path = CGMutablePath()
            path.addLines(between: lassoPoints.map { CGPoint(x: $0.x, y: $0.y) })
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            lassoLayer.path = path
            lassoLayer.lineWidth = 1.4 / zoomHint
            lassoLayer.lineDashPattern = [NSNumber(value: 6 / zoomHint), NSNumber(value: 4 / zoomHint)]
            CATransaction.commit()
            return
        case .moving(let start):
            liveTransform = .translation(point.x - start.x, point.y - start.y)
        case .scaling(let anchor, let startDistance):
            liveTransform = .scale(max(0.1, point.distance(to: anchor) / startDistance), around: anchor)
        case .rotating(let center, let startAngle):
            liveTransform = .rotation(atan2(point.y - center.y, point.x - center.x) - startAngle, around: center)
        }
        updateSelectionLayer()
        setNeedsDisplay()
    }

    private func endLasso() {
        guard let drag = lassoDrag else { return }
        lassoDrag = nil
        switch drag {
        case .drawing:
            lassoLayer.path = nil
            let picked = Lasso.select(document.strokes, lasso: lassoPoints)
            lassoPoints = []
            setSelection(picked)
        case .moving, .scaling, .rotating:
            let transform = liveTransform
            guard transform != .identity else { return }
            let ids = selection
            document.transform(ids: ids, by: transform)
            for id in ids { pathCache[id] = nil }
            setSelection(ids) // Rahmen neu berechnen
            setNeedsDisplay()
            onChange?(document)
        }
    }

    // MARK: Pipette

    private func pickColor(at point: InkPoint) {
        let hit = Eraser.strokesHit(document.strokes, along: [point], radius: 6)
        let topmost = document.strokes.last { hit.contains($0.id) }
        onPickColor?(topmost?.color)
    }

    // MARK: Hilfen

    private func cancelGesture() {
        activeTouch = nil
        rulerEdge = nil
        samples = []
        holdTimer?.invalidate()
        snappedToShape = false
        liveLayer.path = nil
        lassoLayer.path = nil
        lassoPoints = []
        if lassoDrag != nil, liveTransform != .identity {
            liveTransform = .identity
            updateSelectionLayer()
            setNeedsDisplay()
        }
        lassoDrag = nil
        finishErasing()
    }

    private func historyChanged() {
        cancelGesture()
        clearSelection()
        // Die Auswahl gehört zum alten Stand; ohne Speichern und ohne Löschen lösen.
        elementOverlay?.removeFromSuperview()
        elementOverlay = nil
        if selectedElementID != nil {
            selectedElementID = nil
            isNewElement = false
            onElementChange?(nil)
        }
        pathCache = [:]
        setNeedsDisplay()
        onChange?(document)
    }

    private func cgRect(_ r: InkRect) -> CGRect {
        CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height).insetBy(dx: -2, dy: -2)
    }
}
