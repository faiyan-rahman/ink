import InkCore
import SwiftUI
import UIKit

/// Blättern durch die Seiten eines Notizbuchs.
///
/// - Ein Finger wischt zur nächsten/vorigen Seite (auch zurück zum Deckblatt).
/// - Zwei Finger zoomen und verschieben innerhalb der Seite.
/// - Der Stift schreibt immer – er blättert nie aus Versehen.
/// - Nur die aktuelle Seite und ihre Nachbarn sind geladen (spart Speicher).
final class NotebookPagerView: UIScrollView, UIScrollViewDelegate {
    struct PageInfo: Equatable {
        let id: UUID
        let size: CGSize
        /// `nil` = Deckblatt oder PDF-Seite
        let paper: PaperSpec?
        let cover: CoverStyle
        let title: String
        /// Liegt eine PDF-Seite unter der Zeichenfläche?
        var pdf: PDFPageRef?
        /// Eigenes Foto als Deckblatt.
        var coverPhoto: UUID?
    }

    /// Eine Seite wurde geladen – Striche und Werkzeug setzen.
    var provideCanvas: (@MainActor (InkCanvasView, UUID) -> Void)?
    /// Eine Seite wird entladen – vorher speichern.
    var releaseCanvas: (@MainActor (UUID) -> Void)?
    var onPageChange: (@MainActor (Int, UUID) -> Void)?

    private(set) var pages: [PageInfo] = []
    private(set) var currentIndex = 0
    private var loaded: [UUID: PageScrollView] = [:]
    private var coverHosts: [UUID: UIViewController] = [:]
    private var lastWidth: CGFloat = 0

    var fingerDrawing = false {
        didSet {
            // Wer mit dem Finger schreibt, blättert mit zwei Fingern.
            panGestureRecognizer.minimumNumberOfTouches = fingerDrawing ? 2 : 1
            panGestureRecognizer.maximumNumberOfTouches = fingerDrawing ? 2 : 1
            for page in loaded.values { page.fingerDrawing = fingerDrawing }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        isPagingEnabled = true
        alwaysBounceHorizontal = true
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        delaysContentTouches = false
        backgroundColor = .clear
        panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        panGestureRecognizer.maximumNumberOfTouches = 1 // zwei Finger gehören dem Zoom
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) wird nicht benutzt")
    }

    var loadedCanvases: [InkCanvasView] { loaded.values.map(\.canvas) }

    override func touchesShouldCancel(in view: UIView) -> Bool {
        view.isInsidePageTool ? false : super.touchesShouldCancel(in: view)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        pageToolClaims(gestureRecognizer) ? false : super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    func setPages(_ new: [PageInfo]) {
        guard new != pages else { return }
        let currentID = pages.indices.contains(currentIndex) ? pages[currentIndex].id : nil
        // Seiten, die weg sind oder sich geändert haben (Format, Titel …), neu aufbauen
        for id in Array(loaded.keys) {
            let old = pages.first { $0.id == id }
            let updated = new.first { $0.id == id }
            if updated == nil || updated != old { unload(id) }
        }
        pages = new
        if let currentID, let index = new.firstIndex(where: { $0.id == currentID }) {
            currentIndex = index
        } else {
            currentIndex = min(currentIndex, max(0, new.count - 1))
        }
        setNeedsLayout()
        layoutIfNeeded()
        contentOffset.x = CGFloat(currentIndex) * bounds.width
        reportPage()
    }

    /// Zu einer Seite blättern. `false`, wenn es sie (noch) nicht gibt.
    @discardableResult
    func scroll(toPage id: UUID, animated: Bool) -> Bool {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return false }
        isScrollEnabled = true
        setContentOffset(CGPoint(x: CGFloat(index) * bounds.width, y: 0), animated: animated)
        if !animated { updateCurrentIndex() }
        return true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        guard width > 0 else { return }
        contentSize = CGSize(width: width * CGFloat(pages.count), height: bounds.height)
        if width != lastWidth {
            lastWidth = width
            contentOffset.x = CGFloat(currentIndex) * width
        }
        updateLoadedPages()
        for (id, page) in loaded {
            guard let index = pages.firstIndex(where: { $0.id == id }) else { continue }
            let frame = CGRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.height)
            if page.frame != frame { page.frame = frame }
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateCurrentIndex()
    }

    private func updateCurrentIndex() {
        let width = bounds.width
        guard width > 0, !pages.isEmpty else { return }
        let index = max(0, min(pages.count - 1, Int((contentOffset.x / width).rounded())))
        guard index != currentIndex else { return }
        currentIndex = index
        updateLoadedPages()
        setNeedsLayout()
        reportPage()
    }

    private func reportPage() {
        guard pages.indices.contains(currentIndex) else { return }
        let index = currentIndex, id = pages[currentIndex].id
        // Nicht während SwiftUI gerade aktualisiert – einen Takt später melden.
        DispatchQueue.main.async { [weak self] in self?.onPageChange?(index, id) }
    }

    private func updateLoadedPages() {
        let window = pages.indices.filter { abs($0 - currentIndex) <= 1 }
        let keep = Set(window.map { pages[$0].id })
        for id in Array(loaded.keys) where !keep.contains(id) { unload(id) }
        for index in window where loaded[pages[index].id] == nil {
            load(pages[index])
        }
    }

    private func load(_ info: PageInfo) {
        var cover: UIView?
        if let pdf = info.pdf {
            cover = PDFPageBackgroundView(ref: pdf, pageSize: info.size)
        } else if info.paper == nil {
            let host = UIHostingController(rootView: CoverPageView(style: info.cover, title: info.title, photoID: info.coverPhoto))
            host.view.backgroundColor = .clear
            host.view.isUserInteractionEnabled = false
            coverHosts[info.id] = host // festhalten, sonst verschwindet das Cover
            cover = host.view
        }
        let page = PageScrollView(pageSize: info.size, cover: cover)
        page.canvas.paper = info.paper
        page.canvas.textSelector = info.pdf.map { PDFTextSelector(ref: $0) }
        page.fingerDrawing = fingerDrawing
        page.onZoomChanged = { [weak self] zoomed in
            // Gezoomt: nicht blättern, damit man in der Seite verschieben kann.
            self?.isScrollEnabled = !zoomed
        }
        addSubview(page)
        loaded[info.id] = page
        provideCanvas?(page.canvas, info.id)
    }

    /// Alles speichern und freigeben, bevor die Ansicht verschwindet.
    func releaseAll() {
        for id in Array(loaded.keys) { unload(id) }
    }

    private func unload(_ id: UUID) {
        guard let page = loaded.removeValue(forKey: id) else { return }
        releaseCanvas?(id)
        page.removeFromSuperview()
        coverHosts[id] = nil
        isScrollEnabled = true
    }
}

/// Eine Seite: zoomen mit zwei Fingern, verschieben mit einem (beim Schreiben
/// mit dem Pencil) bzw. zwei Fingern (beim Schreiben mit dem Finger).
/// Zoomt man kleiner als die ganze Seite, federt sie zurück an ihren Platz.
final class PageScrollView: UIScrollView, UIScrollViewDelegate {
    /// Trägt den Schatten (der Inhalt darin hat runde Ecken).
    let pageView = UIView()
    let canvas: InkCanvasView
    private let pdfBackground: PDFPageBackgroundView?
    var onZoomChanged: (@MainActor (Bool) -> Void)?

    var fingerDrawing = false {
        didSet {
            canvas.allowsFingerDrawing = fingerDrawing
            panGestureRecognizer.minimumNumberOfTouches = fingerDrawing ? 2 : 1
        }
    }

    private var fitScale: CGFloat = 1
    private var lastBoundsSize: CGSize = .zero
    private let cornerRadius: CGFloat = 12

    init(pageSize: CGSize, cover: UIView?) {
        pageView.frame = CGRect(origin: .zero, size: pageSize)
        canvas = InkCanvasView(frame: pageView.bounds)
        pdfBackground = cover as? PDFPageBackgroundView
        super.init(frame: .zero)
        delegate = self

        pageView.layer.shadowColor = UIColor.black.cgColor
        pageView.layer.shadowOpacity = 0.16
        pageView.layer.shadowRadius = 16
        pageView.layer.shadowOffset = CGSize(width: 0, height: 8)
        pageView.layer.shadowPath = UIBezierPath(roundedRect: pageView.bounds, cornerRadius: cornerRadius).cgPath

        if let cover {
            cover.frame = pageView.bounds
            cover.layer.cornerRadius = cornerRadius
            cover.layer.cornerCurve = .continuous
            cover.clipsToBounds = true
            pageView.addSubview(cover)
        }
        canvas.layer.cornerRadius = cornerRadius
        canvas.layer.cornerCurve = .continuous
        canvas.clipsToBounds = true
        pageView.addSubview(canvas)

        addSubview(pageView)
        contentSize = pageSize
        delaysContentTouches = false
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        bouncesZoom = true
        backgroundColor = .clear
        let fingers = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        panGestureRecognizer.allowedTouchTypes = fingers
        pinchGestureRecognizer?.allowedTouchTypes = fingers
        panGestureRecognizer.minimumNumberOfTouches = 1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) wird nicht benutzt")
    }

    override func touchesShouldCancel(in view: UIView) -> Bool {
        view.isInsidePageTool ? false : super.touchesShouldCancel(in: view)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        pageToolClaims(gestureRecognizer) ? false : super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.size != lastBoundsSize else { return }
        lastBoundsSize = bounds.size
        let page = pageView.bounds.size
        // Ganze Seite sichtbar – oben Platz für die Leiste, unten für die Werkzeuge
        // Lag die Seite passend im Bild, bleibt das auch so, wenn der Platz sich ändert
        // (Drehen des iPads, Seite an Seite).
        let wasFitted = abs(zoomScale - fitScale) < 0.001 || zoomScale == 1
        fitScale = min((bounds.width - 48) / page.width, (bounds.height - 176) / page.height)
        minimumZoomScale = fitScale * 0.6 // kurz kleiner ziehen geht, dann federt es zurück
        maximumZoomScale = max(fitScale * 5, 3)
        if zoomScale < fitScale || wasFitted { zoomScale = fitScale }
        updateResolution(zoom: zoomScale)
        centerPage()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        pageView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerPage()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        if scale < fitScale {
            // Zurück an ihren Platz
            setZoomScale(fitScale, animated: true)
            updateResolution(zoom: fitScale)
            onZoomChanged?(false)
            return
        }
        updateResolution(zoom: scale)
        onZoomChanged?(scale > fitScale * 1.05)
    }

    private func updateResolution(zoom: CGFloat) {
        canvas.updateResolution(zoom: zoom)
        pdfBackground?.updateResolution(pixelsPerPoint: traitCollection.displayScale * max(zoom, 1))
    }

    private func centerPage() {
        let size = pageView.frame.size
        let x = max(24, (bounds.width - size.width) / 2)
        let y = max(80, (bounds.height - size.height) / 2 - 12)
        contentInset = UIEdgeInsets(top: y, left: x, bottom: max(bounds.height - size.height - y, 104), right: x)
    }
}

/// Das Deckblatt als ganze Seite.
struct CoverPageView: View {
    let style: CoverStyle
    let title: String
    var photoID: UUID?

    var body: some View {
        CoverSurface(style: style, title: title.isEmpty ? "Ohne Titel" : title, photoID: photoID)
            .ignoresSafeArea()
    }
}
