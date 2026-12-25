import InkCore
import SwiftUI
import UIKit

/// Wie Textblasen und Sticker aussehen: Schriften, Größen, Zeichnen.
@MainActor
enum ElementStyle {
    struct FontChoice: Identifiable {
        let id: String
        let name: String
    }

    /// Alle sind auf dem iPad vorinstalliert. Die ersten vier sind Systemschriften.
    static let fonts: [FontChoice] = [
        FontChoice(id: "sf", name: "SF Pro"),
        FontChoice(id: "sf-rounded", name: "SF Rounded"),
        FontChoice(id: "sf-serif", name: "New York"),
        FontChoice(id: "sf-mono", name: "SF Mono"),
        FontChoice(id: "Avenir Next", name: "Avenir Next"),
        FontChoice(id: "Helvetica Neue", name: "Helvetica Neue"),
        FontChoice(id: "Futura", name: "Futura"),
        FontChoice(id: "Georgia", name: "Georgia"),
        FontChoice(id: "Noteworthy", name: "Noteworthy"),
        FontChoice(id: "Chalkboard SE", name: "Chalkboard"),
        FontChoice(id: "Marker Felt", name: "Marker Felt"),
        FontChoice(id: "Bradley Hand", name: "Bradley Hand"),
        FontChoice(id: "Snell Roundhand", name: "Snell Roundhand"),
    ]

    static let weightNames = ["Dünn", "Normal", "Mittel", "Halbfett", "Fett", "Sehr fett"]

    static let bubbleColors: [(name: String, color: InkColor)] = [
        ("Weiß", InkColor(rgba: 0xFFFFFFFF)),
        ("Gelb", InkColor(rgba: 0xFFF1A8FF)),
        ("Rosa", InkColor(rgba: 0xFFD3DEFF)),
        ("Grün", InkColor(rgba: 0xCDEFD8FF)),
        ("Blau", InkColor(rgba: 0xCFE2FFFF)),
        ("Violett", InkColor(rgba: 0xE2D9FFFF)),
    ]

    static func fontName(id: String) -> String {
        fonts.first { $0.id == id }?.name ?? id
    }

    static func uiFont(for element: PageElement) -> UIFont {
        let size = CGFloat(element.size)
        let weights: [UIFont.Weight] = [.light, .regular, .medium, .semibold, .bold, .heavy]
        let weight = weights[max(0, min(weights.count - 1, element.weight))]
        let designs: [String: UIFontDescriptor.SystemDesign] = [
            "sf": .default, "sf-rounded": .rounded, "sf-serif": .serif, "sf-mono": .monospaced,
        ]
        if let design = designs[element.font] {
            let base = UIFont.systemFont(ofSize: size, weight: weight)
            guard let descriptor = base.fontDescriptor.withDesign(design) else { return base }
            return UIFont(descriptor: descriptor, size: size)
        }
        let descriptor = UIFontDescriptor(fontAttributes: [
            .family: element.font,
            .traits: [UIFontDescriptor.TraitKey.weight: weight.rawValue],
        ])
        return UIFont(descriptor: descriptor, size: size)
    }

    static func uiColor(_ color: InkColor) -> UIColor {
        UIColor(red: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
    }

    static let noteColor = InkColor(rgba: 0xFFF1A8FF)

    static func padding(for element: PageElement) -> CGFloat {
        switch element.kind {
        case .sticker: 2
        case .text: 10
        case .note: 14
        case .image: 0
        }
    }

    private static func attributes(for element: PageElement) -> [NSAttributedString.Key: Any] {
        [.font: uiFont(for: element), .foregroundColor: uiColor(element.color)]
    }

    /// Größe des Kastens auf der Seite.
    static func size(of element: PageElement) -> CGSize {
        if element.kind == .image {
            return CGSize(width: element.width, height: element.width * (element.aspect ?? 1))
        }
        let pad = padding(for: element)
        let available = element.kind == .sticker
            ? CGFloat.greatestFiniteMagnitude
            : max(1, CGFloat(element.width) - 2 * pad)
        let text = element.text.isEmpty ? " " : element.text
        let measured = (text as NSString).boundingRect(
            with: CGSize(width: available, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes(for: element),
            context: nil)
        var height = ceil(measured.height) + 2 * pad
        if element.kind == .note { height = max(height, CGFloat(element.width) * 0.85) } // fast quadratisch
        let width = element.kind == .sticker ? ceil(measured.width) + 2 * pad : CGFloat(element.width)
        return CGSize(width: width, height: height)
    }

    /// Element samt Drehung an seiner Stelle auf der Seite zeichnen.
    static func draw(_ element: PageElement, in ctx: CGContext) {
        let box = size(of: element)
        ctx.saveGState()
        ctx.translateBy(x: element.x, y: element.y)
        ctx.rotate(by: element.rotation)
        drawContent(element, in: CGRect(x: -box.width / 2, y: -box.height / 2, width: box.width, height: box.height),
                    ctx: ctx, includeText: true)
        ctx.restoreGState()
    }

    /// Fläche, die das Element höchstens bedeckt (auch gedreht).
    static func outerRect(of element: PageElement) -> CGRect {
        let box = size(of: element)
        let radius = Double(hypot(box.width, box.height)) / 2
        return CGRect(x: element.x - radius, y: element.y - radius, width: 2 * radius, height: 2 * radius)
    }

    /// Blase und Text (oder das Bild) in einem ungedrehten Rechteck.
    static func drawContent(_ element: PageElement, in box: CGRect, ctx: CGContext, includeText: Bool) {
        if element.kind == .image {
            if let id = element.imageID, let image = PageImages.shared.image(id) {
                image.draw(in: box)
            } else {
                // Kommt gleich aus der Cloud.
                ctx.setFillColor(UIColor.secondarySystemFill.cgColor)
                ctx.addPath(UIBezierPath(roundedRect: box, cornerRadius: 10).cgPath)
                ctx.fillPath()
            }
            return
        }
        if element.kind == .note {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 8, color: UIColor.black.withAlphaComponent(0.22).cgColor)
            ctx.setFillColor(uiColor(element.background ?? noteColor).cgColor)
            ctx.addPath(UIBezierPath(roundedRect: box, cornerRadius: 5).cgPath)
            ctx.fillPath()
            ctx.restoreGState()
        } else if let background = element.background {
            ctx.setFillColor(uiColor(background).cgColor)
            ctx.addPath(UIBezierPath(roundedRect: box, cornerRadius: 14).cgPath)
            ctx.fillPath()
        }
        guard includeText else { return }
        (element.text as NSString).draw(
            with: box.insetBy(dx: padding(for: element), dy: padding(for: element)),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes(for: element),
            context: nil)
    }

    /// Liegt der Punkt der Seite auf dem Element?
    static func contains(_ element: PageElement, point: InkPoint) -> Bool {
        let dx = point.x - element.x, dy = point.y - element.y
        let c = cos(-element.rotation), s = sin(-element.rotation)
        let box = size(of: element)
        return abs(dx * c - dy * s) <= Double(box.width) / 2 && abs(dx * s + dy * c) <= Double(box.height) / 2
    }
}

extension UIView {
    /// Berührungen hier dürfen die Seite nicht verschieben oder weiterblättern.
    var isInsidePageTool: Bool {
        var view: UIView? = self
        while let current = view {
            if current is PageElementOverlay || current is PageRulerView { return true }
            view = current.superview
        }
        return false
    }
}

extension UIScrollView {
    /// Soll das Wischen hier die Seite bewegen – oder gehört es einem Element
    /// oder dem Lineal? Antwort für `gestureRecognizerShouldBegin`.
    func pageToolClaims(_ gesture: UIGestureRecognizer) -> Bool {
        let isPan = gesture === panGestureRecognizer
        guard isPan || gesture === pinchGestureRecognizer,
              let hit = hitTest(gesture.location(in: self), with: nil)
        else { return false }
        if isPan, let canvas = hit as? InkCanvasView, canvas.hasElementForFinger(at: gesture.location(in: canvas)) {
            return true
        }
        // Mit zwei Fingern auf dem Lineal wird gedreht, nicht gezoomt.
        return isPan ? hit.isInsidePageTool : hit is PageRulerView
    }
}

/// Rahmen um das ausgewählte Element: ziehen zum Verschieben, Griff unten rechts
/// für die Größe, Griff oben zum Drehen, Antippen eines Textes zum Schreiben.
/// Während des Schreibens gehört das Innere dem Text – dann verschiebt der
/// Griff oben links.
final class PageElementOverlay: UIView, UITextViewDelegate {
    private enum Grip {
        case body, move, resize, rotate
    }

    private(set) var element: PageElement
    /// Vor der ersten Änderung einer Geste (für Rückgängig).
    var onBeginChange: (@MainActor () -> Void)?
    /// `finished`: Die Geste ist zu Ende, jetzt speichern.
    var onChange: (@MainActor (PageElement, _ finished: Bool) -> Void)?
    var zoom: CGFloat = 1 {
        didSet { relayout() }
    }

    private let border = CAShapeLayer()
    private let handles = CAShapeLayer()
    private let moveIcon = UIImageView(image: UIImage(systemName: "arrow.up.and.down.and.arrow.left.and.right"))
    private var textView: UITextView?

    private var dragTouch: UITouch?
    private var grip = Grip.body
    private var dragStart = CGPoint.zero
    private var startElement: PageElement
    private var didMove = false
    private var tapEdits = true

    init(element: PageElement) {
        self.element = element
        startElement = element
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        border.fillColor = nil
        border.strokeColor = UIColor(Esro.indigo).cgColor
        handles.fillColor = UIColor.white.cgColor
        handles.strokeColor = UIColor(Esro.indigo).cgColor
        layer.addSublayer(border)
        layer.addSublayer(handles)
        moveIcon.tintColor = UIColor(Esro.indigo)
        moveIcon.backgroundColor = .white
        moveIcon.contentMode = .center
        moveIcon.layer.borderColor = UIColor(Esro.indigo).cgColor
        addSubview(moveIcon)
        relayout()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) wird nicht benutzt")
    }

    var isEditingText: Bool { textView != nil }

    /// Änderung von außen (Schrift, Farbe, Größe …).
    func update(_ new: PageElement) {
        element = new
        applyStyleToTextView()
        relayout()
    }

    func beginEditing() {
        guard element.isText, textView == nil else { return }
        onBeginChange?()
        let view = UITextView()
        view.delegate = self
        view.backgroundColor = .clear
        view.isScrollEnabled = false
        view.textContainer.lineFragmentPadding = 0
        let pad = ElementStyle.padding(for: element)
        view.textContainerInset = UIEdgeInsets(top: pad, left: pad, bottom: pad, right: pad)
        view.text = element.text
        insertSubview(view, belowSubview: moveIcon)
        textView = view
        applyStyleToTextView()
        relayout()
        view.becomeFirstResponder()
    }

    private func applyStyleToTextView() {
        textView?.font = ElementStyle.uiFont(for: element)
        textView?.textColor = ElementStyle.uiColor(element.color)
    }

    func textViewDidChange(_ view: UITextView) {
        let oldHeight = ElementStyle.size(of: element).height
        element.text = view.text
        // Die Blase wächst nach unten, die erste Zeile bleibt, wo sie ist.
        let grown = Double(ElementStyle.size(of: element).height - oldHeight) / 2
        element.x -= sin(element.rotation) * grown
        element.y += cos(element.rotation) * grown
        relayout()
        onChange?(element, true)
    }

    // MARK: Aufbau

    private var margin: CGFloat { 36 / zoom }

    private var boxRect: CGRect {
        CGRect(origin: CGPoint(x: margin, y: margin), size: ElementStyle.size(of: element))
    }

    private var resizeCenter: CGPoint { CGPoint(x: boxRect.maxX, y: boxRect.maxY) }
    private var rotateCenter: CGPoint { CGPoint(x: boxRect.midX, y: boxRect.minY - 24 / zoom) }
    private var moveCenter: CGPoint { CGPoint(x: boxRect.minX, y: boxRect.minY) }

    private func relayout() {
        let box = boxRect
        transform = .identity
        bounds = CGRect(x: 0, y: 0, width: box.width + 2 * margin, height: box.height + 2 * margin)
        center = CGPoint(x: element.x, y: element.y)
        transform = CGAffineTransform(rotationAngle: element.rotation)
        textView?.frame = box

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        border.path = UIBezierPath(roundedRect: box, cornerRadius: 8 / zoom).cgPath
        border.lineWidth = 1.4 / zoom
        border.lineDashPattern = [NSNumber(value: Double(6 / zoom)), NSNumber(value: Double(4 / zoom))]
        let radius = 8 / zoom
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: resizeCenter.x - radius, y: resizeCenter.y - radius, width: 2 * radius, height: 2 * radius))
        path.move(to: CGPoint(x: box.midX, y: box.minY))
        path.addLine(to: rotateCenter)
        path.addEllipse(in: CGRect(x: rotateCenter.x - radius, y: rotateCenter.y - radius, width: 2 * radius, height: 2 * radius))
        handles.path = path
        handles.lineWidth = 1.6 / zoom
        CATransaction.commit()
        let iconSize = 26 / zoom
        moveIcon.bounds = CGRect(x: 0, y: 0, width: iconSize, height: iconSize)
        moveIcon.center = moveCenter
        moveIcon.layer.cornerRadius = iconSize / 2
        moveIcon.layer.borderWidth = 1.6 / zoom
        moveIcon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12 / zoom, weight: .semibold)
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ElementStyle.drawContent(element, in: boxRect, ctx: ctx, includeText: textView == nil)
    }

    // MARK: Berührungen

    private func isNear(_ point: CGPoint, _ target: CGPoint) -> Bool {
        hypot(point.x - target.x, point.y - target.y) <= 22 / zoom
    }

    private func isOnHandle(_ point: CGPoint) -> Bool {
        isNear(point, moveCenter) || isNear(point, resizeCenter) || isNear(point, rotateCenter)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        boxRect.contains(point) || isOnHandle(point)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // Griffe gehen vor, auch dort, wo sie über dem Text liegen.
        isOnHandle(point) ? self : super.hitTest(point, with: event)
    }

    /// Eine Geste beginnen. `edits`: Antippen öffnet danach den Text.
    func startDrag(_ touch: UITouch, edits: Bool) {
        guard dragTouch == nil, let parent = superview else { return }
        dragTouch = touch
        tapEdits = edits
        let local = touch.location(in: self)
        if isNear(local, moveCenter) {
            grip = .move
        } else if isNear(local, resizeCenter) {
            grip = .resize
        } else if isNear(local, rotateCenter) {
            grip = .rotate
        } else {
            grip = .body
        }
        dragStart = touch.location(in: parent)
        startElement = element
        didMove = false
    }

    func continueDrag(_ touch: UITouch) {
        guard touch === dragTouch, let parent = superview else { return }
        let point = touch.location(in: parent)
        if !didMove {
            guard hypot(point.x - dragStart.x, point.y - dragStart.y) > 3 / zoom else { return }
            didMove = true
            onBeginChange?()
        }
        let middle = CGPoint(x: startElement.x, y: startElement.y)
        switch grip {
        case .body, .move:
            element.x = min(Double(parent.bounds.width), max(0, startElement.x + Double(point.x - dragStart.x)))
            element.y = min(Double(parent.bounds.height), max(0, startElement.y + Double(point.y - dragStart.y)))
        case .resize:
            let before = max(1, hypot(dragStart.x - middle.x, dragStart.y - middle.y))
            let ratio = Double(hypot(point.x - middle.x, point.y - middle.y) / before)
            if element.kind == .sticker {
                element.size = min(PageElement.sizeRange.upperBound, max(PageElement.sizeRange.lowerBound, startElement.size * ratio))
            } else {
                element.width = min(Double(parent.bounds.width), max(PageElement.minTextWidth, startElement.width * ratio))
            }
        case .rotate:
            let now = atan2(point.y - middle.y, point.x - middle.x)
            let then = atan2(dragStart.y - middle.y, dragStart.x - middle.x)
            let angle = startElement.rotation + Double(now - then)
            // Nahe an gerade rastet es ein.
            element.rotation = abs(remainder(angle, 2 * .pi)) < 0.05 ? 0 : angle
        }
        relayout()
        onChange?(element, false)
    }

    func endDrag(_ touch: UITouch, cancelled: Bool) {
        guard touch === dragTouch else { return }
        dragTouch = nil
        if didMove {
            onChange?(element, true)
        } else if !cancelled, grip == .body, tapEdits {
            beginEditing()
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { startDrag(touch, edits: true) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = dragTouch, touches.contains(touch) { continueDrag(touch) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = dragTouch, touches.contains(touch) { endDrag(touch, cancelled: false) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = dragTouch, touches.contains(touch) { endDrag(touch, cancelled: true) }
    }
}

/// Alles, was man auf die Seite legen kann: Foto, Haftnotiz, Sticker.
struct InsertPicker: View {
    let model: LibraryModel
    let onPhoto: (PhotoPurpose) -> Void
    let onNote: () -> Void
    let onEmoji: (String) -> Void
    let onOwnSticker: (StickerLibrary.Item) -> Void

    private static let groups: [(title: String, stickers: [String])] = [
        ("WELTRAUM", ["🪐", "🚀", "🌙", "⭐️", "🌟", "✨", "☄️", "🌍", "🛰️", "👽", "👩‍🚀", "🌌"]),
        ("LERNEN", ["📌", "📎", "✏️", "📚", "🎓", "🧠", "💡", "📝", "🔖", "📅", "⏰", "🔬"]),
        ("MARKIEREN", ["✅", "❌", "❗️", "❓", "⚠️", "🔥", "💯", "👉", "➡️", "🎯", "🏆", "🔑"]),
        ("STIMMUNG", ["😀", "😂", "🥲", "😍", "😴", "🤯", "😎", "🥳", "👍", "👏", "💙", "🎉"]),
    ]

    private var grid: [GridItem] {
        Array(repeating: GridItem(.fixed(46), spacing: 4), count: 6)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    action("Foto", systemImage: "photo") { onPhoto(.page) }
                    action("Haftnotiz", systemImage: "note.text", perform: onNote)
                }

                SectionTitle(text: "MEINE STICKER")
                LazyVGrid(columns: grid, spacing: 4) {
                    Button {
                        onPhoto(.sticker)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 20, weight: .medium))
                            .frame(width: 46, height: 46)
                            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Eigener Sticker aus einem Foto")

                    ForEach(model.stickers) { item in
                        Button {
                            onOwnSticker(item)
                        } label: {
                            Group {
                                if let image = PageImages.shared.image(item.id) {
                                    Image(uiImage: image).resizable().scaledToFit()
                                } else {
                                    ProgressView()
                                }
                            }
                            .frame(width: 42, height: 42)
                            .frame(width: 46, height: 46)
                        }
                        .buttonStyle(PressableStyle())
                        .contextMenu {
                            Button("Aus meinen Stickern entfernen", systemImage: "trash", role: .destructive) {
                                model.removeSticker(item.id)
                            }
                        }
                    }
                }

                ForEach(Self.groups, id: \.title) { group in
                    SectionTitle(text: group.title)
                    LazyVGrid(columns: grid, spacing: 4) {
                        ForEach(group.stickers, id: \.self) { sticker in
                            Button {
                                onEmoji(sticker)
                            } label: {
                                Text(sticker)
                                    .font(.system(size: 30))
                                    .frame(width: 46, height: 46)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
            }
            .padding(18)
        }
        .frame(width: 340, height: 440)
    }

    private func action(_ title: String, systemImage: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Leiste für das ausgewählte Element.
struct ElementBar: View {
    let editor: InkEditorModel
    let element: PageElement

    @State private var showColors = false

    var body: some View {
        HStack(spacing: 6) {
            if element.isText {
                fontMenu
                weightMenu
                colorButton
                bubbleMenu
            }
            HStack(spacing: 6) {
                Image(systemName: "textformat.size")
                    .foregroundStyle(.secondary)
                Slider(value: sizeBinding, in: sizeRange)
                    .frame(width: 120)
                Text("\(Int(shownSize.rounded()))")
                    .font(.footnote.monospacedDigit())
                    .frame(width: 30, alignment: .trailing)
            }
            .padding(.horizontal, 6)
            iconButton("Duplizieren", systemImage: "plus.square.on.square") { editor.duplicateSelectedElement() }
            iconButton("Löschen", systemImage: "trash", tint: .red) { editor.deleteSelectedElement() }
            iconButton("Fertig", systemImage: "checkmark") { editor.deselectElement() }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .esroGlass(in: Capsule())
    }

    private var sizeRange: ClosedRange<Double> {
        switch element.kind {
        case .sticker: 16...300
        case .image: 40...1000
        case .text, .note: 10...96
        }
    }

    private var shownSize: Double {
        element.kind == .image ? element.width : element.size
    }

    private var sizeBinding: Binding<Double> {
        Binding(
            get: { min(sizeRange.upperBound, max(sizeRange.lowerBound, shownSize)) },
            set: { value in
                editor.updateSelectedElement { changed in
                    if changed.kind == .image {
                        changed.width = value
                    } else {
                        changed.size = value
                    }
                }
            })
    }

    private var fontMenu: some View {
        Menu {
            ForEach(ElementStyle.fonts) { font in
                Button {
                    editor.updateSelectedElement { $0.font = font.id }
                } label: {
                    if font.id == element.font {
                        Label(font.name, systemImage: "checkmark")
                    } else {
                        Text(font.name)
                    }
                }
            }
        } label: {
            menuLabel(ElementStyle.fontName(id: element.font))
        }
    }

    private var weightMenu: some View {
        Menu {
            ForEach(ElementStyle.weightNames.indices, id: \.self) { index in
                Button {
                    editor.updateSelectedElement { $0.weight = index }
                } label: {
                    if index == element.weight {
                        Label(ElementStyle.weightNames[index], systemImage: "checkmark")
                    } else {
                        Text(ElementStyle.weightNames[index])
                    }
                }
            }
        } label: {
            menuLabel(ElementStyle.weightNames[max(0, min(PageElement.maxWeight, element.weight))])
        }
    }

    private var colorButton: some View {
        Button {
            showColors = true
        } label: {
            Circle()
                .fill(element.color.swiftUIColor)
                .frame(width: 24, height: 24)
                .overlay(Circle().stroke(Color.black.opacity(0.12), lineWidth: 1))
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Textfarbe")
        .popover(isPresented: $showColors) {
            HStack(spacing: 8) {
                ForEach(InkEditorModel.palette(for: .ballpoint), id: \.self) { color in
                    Button {
                        editor.updateSelectedElement { $0.color = color }
                    } label: {
                        Circle()
                            .fill(color.swiftUIColor)
                            .frame(width: 30, height: 30)
                            .overlay(Circle().stroke(Color.black.opacity(0.12), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                ColorPicker(
                    "Eigene Farbe",
                    selection: Binding(
                        get: { element.color.swiftUIColor },
                        set: { color in editor.updateSelectedElement { $0.color = InkColor(color) } }),
                    supportsOpacity: false)
                    .labelsHidden()
            }
            .padding(14)
        }
    }

    private var bubbleMenu: some View {
        Menu {
            Button(element.kind == .note ? "Standard" : "Keine Blase") {
                editor.updateSelectedElement { $0.background = nil }
            }
            ForEach(ElementStyle.bubbleColors, id: \.name) { bubble in
                Button(bubble.name) {
                    editor.updateSelectedElement { $0.background = bubble.color }
                }
            }
        } label: {
            Image(systemName: element.background == nil ? "bubble.left" : "bubble.left.fill")
                .foregroundStyle(Color.primary)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Blase")
    }

    private func menuLabel(_ title: String) -> some View {
        HStack(spacing: 4) {
            Text(title).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.caption2)
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.secondary.opacity(0.12), in: Capsule())
    }

    private func iconButton(_ title: String, systemImage: String, tint: Color = .primary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(tint)
        .accessibilityLabel(title)
    }
}
