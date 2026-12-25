import InkCore
import SwiftUI
import UIKit

enum CanvasTool: Equatable {
    case pen(PenKind)
    case eraser(partial: Bool)
    /// Farbe von einer Linie auf der Seite aufnehmen.
    case pipette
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
        didSet { if tool != oldValue { cancelGesture() } }
    }
    var penColor: InkColor = .ink
    var penSettings = PenSettings.defaults(for: .ballpoint)
    /// Radius des Radierers in Punkten.
    var eraserRadius: Double = 10
    var allowsFingerDrawing = false
    var template: PaperTemplate = .blank {
        didSet { if template != oldValue { setNeedsDisplay() } }
    }
    /// Wird nach jeder abgeschlossenen Änderung aufgerufen.
    var onChange: (@MainActor (InkDocument) -> Void)?
    /// Pipette: aufgenommene Farbe (`nil` = dort war keine Linie).
    var onPickColor: (@MainActor (InkColor?) -> Void)?

    private(set) var document = InkDocument()
    private var pathCache: [UUID: CGPath] = [:]
    private let liveLayer = CAShapeLayer()
    private let eraserRing = CAShapeLayer()

    private var activeTouch: UITouch?
    private var startTime: TimeInterval = 0
    private var samples: [StrokeSample] = []
    private var lastEraserPoint: InkPoint?
    private var erasedInThisGesture = false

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
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) wird nicht benutzt")
    }

    // MARK: Öffentlich

    func load(_ strokes: [Stroke]) {
        cancelGesture()
        document = InkDocument(strokes: strokes)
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

    /// Schärfe an den Zoom anpassen (höchstens 3-fach, sonst wird der Speicher knapp).
    func updateResolution(zoom: CGFloat) {
        let scale = traitCollection.displayScale * min(max(zoom, 1), 3)
        guard abs(contentScaleFactor - scale) > 0.01 else { return }
        contentScaleFactor = scale
        liveLayer.contentsScale = scale
        eraserRing.contentsScale = scale
        setNeedsDisplay()
    }

    // MARK: Zeichnen

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        PaperRenderer.draw(template, in: ctx, size: bounds.size, dirty: rect)
        let dirty = InkRect(minX: rect.minX, minY: rect.minY, maxX: rect.maxX, maxY: rect.maxY)
        for stroke in document.strokes where stroke.bounds.intersects(dirty) {
            InkRenderer.fill(cachedPath(for: stroke), stroke: stroke, in: ctx)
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
        guard activeTouch == nil,
              let touch = touches.first(where: { $0.type == .pencil || allowsFingerDrawing || tool == .pipette })
        else { return }
        activeTouch = touch
        startTime = touch.timestamp
        switch tool {
        case .pen:
            samples = [sample(from: touch)]
            updateLiveStroke(predicted: [])
        case .eraser:
            erasedInThisGesture = false
            let point = location(of: touch)
            lastEraserPoint = point
            erase(along: [point])
            showEraser(at: point)
        case .pipette:
            break
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        let coalesced = event?.coalescedTouches(for: touch) ?? [touch]
        switch tool {
        case .pen:
            samples += coalesced.map { sample(from: $0) }
            updateLiveStroke(predicted: event?.predictedTouches(for: touch) ?? [])
        case .eraser:
            let points = coalesced.map { location(of: $0) }
            guard let last = points.last else { return }
            erase(along: [lastEraserPoint ?? last] + points)
            lastEraserPoint = last
            showEraser(at: last)
        case .pipette:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        switch tool {
        case .pen:
            if let final = event?.coalescedTouches(for: touch) {
                samples += final.map { sample(from: $0) }
            }
            commitStroke()
        case .eraser:
            finishErasing()
        case .pipette:
            pickColor(at: location(of: touch))
        }
        activeTouch = nil
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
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
        return StrokeSample(
            location: InkPoint(p.x, p.y),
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
        let all = penSettings.prepared(samples + predicted.map { sample(from: $0) })
        let stroke = Stroke(pen: currentPen, color: penColor, width: currentWidth, samples: all)
        let style = currentPen.style
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        liveLayer.path = InkRenderer.path(for: stroke)
        liveLayer.fillColor = InkRenderer.cgColor(penColor, opacity: style.opacity)
        liveLayer.compositingFilter = style.multiplies ? "multiplyBlendMode" : nil
        CATransaction.commit()
    }

    private func commitStroke() {
        defer { samples = [] }
        guard !samples.isEmpty else {
            liveLayer.path = nil
            return
        }
        let stroke = Stroke(pen: currentPen, color: penColor, width: currentWidth, samples: penSettings.prepared(samples))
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

    // MARK: Pipette

    private func pickColor(at point: InkPoint) {
        let hit = Eraser.strokesHit(document.strokes, along: [point], radius: 6)
        let topmost = document.strokes.last { hit.contains($0.id) }
        onPickColor?(topmost?.color)
    }

    // MARK: Hilfen

    private func cancelGesture() {
        activeTouch = nil
        samples = []
        liveLayer.path = nil
        finishErasing()
    }

    private func historyChanged() {
        cancelGesture()
        pathCache = [:]
        setNeedsDisplay()
        onChange?(document)
    }

    private func cgRect(_ r: InkRect) -> CGRect {
        CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height).insetBy(dx: -2, dy: -2)
    }
}

/// Scrollt und zoomt die Seite – mit Fingern. Der Stift zeichnet.
final class PageScrollView: UIScrollView, UIScrollViewDelegate {
    let canvas: InkCanvasView
    private var didFit = false
    private var lastBoundsSize: CGSize = .zero

    init(pageSize: CGSize) {
        canvas = InkCanvasView(frame: CGRect(origin: .zero, size: pageSize))
        super.init(frame: .zero)
        delegate = self
        addSubview(canvas)
        contentSize = pageSize
        minimumZoomScale = 0.4
        maximumZoomScale = 3
        delaysContentTouches = false // Stift sofort an die Zeichenfläche
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        backgroundColor = .clear
        let fingers = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        panGestureRecognizer.allowedTouchTypes = fingers
        pinchGestureRecognizer?.allowedTouchTypes = fingers
        // Zwei Finger zum Scrollen: eine aufgelegte Hand verschiebt nichts.
        panGestureRecognizer.minimumNumberOfTouches = 2

        canvas.layer.shadowColor = UIColor.black.cgColor
        canvas.layer.shadowOpacity = 0.12
        canvas.layer.shadowRadius = 18
        canvas.layer.shadowOffset = CGSize(width: 0, height: 10)
        canvas.layer.shadowPath = UIBezierPath(rect: CGRect(origin: .zero, size: pageSize)).cgPath
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) wird nicht benutzt")
    }

    func setFingerDrawing(_ enabled: Bool) {
        canvas.allowsFingerDrawing = enabled
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.size != lastBoundsSize else { return }
        lastBoundsSize = bounds.size
        if !didFit {
            didFit = true
            let fit = (bounds.width - 48) / canvas.bounds.width
            let scale = min(maximumZoomScale, max(minimumZoomScale, min(fit, 1.8)))
            zoomScale = scale
            canvas.updateResolution(zoom: scale)
            centerPage()
            contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
        } else {
            centerPage()
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        canvas
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerPage()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        canvas.updateResolution(zoom: scale)
    }

    private func centerPage() {
        let size = canvas.frame.size
        let x = max(24, (bounds.width - size.width) / 2)
        let y = max(24, (bounds.height - size.height) / 2)
        contentInset = UIEdgeInsets(top: y, left: x, bottom: max(y, 140), right: x)
    }
}
