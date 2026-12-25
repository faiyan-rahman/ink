import InkCore
import SwiftUI
import UIKit

/// Das Lineal auf der Seite: schlank und durchscheinend, mit echter
/// Millimeter-Einteilung.
///
/// - Ein Finger verschiebt, der Griff rechts oder zwei Finger drehen.
/// - Zweimal tippen stellt es wieder gerade.
/// - Beginnt der Pencil an einer Kante, läuft der Strich exakt daran entlang.
final class PageRulerView: UIView, UIGestureRecognizerDelegate {
    private(set) var ruler: Ruler
    var onChange: (@MainActor (Ruler) -> Void)?

    private let angleLabel = UILabel()
    private let rotateIcon = UIImageView(image: UIImage(systemName: "arrow.triangle.2.circlepath"))
    private var isRotatingWithGrip = false
    private var gripStartAngle = 0.0
    private var gripStartRuler = 0.0

    private static let gripWidth: CGFloat = 44
    private static let margin: CGFloat = 12

    init(ruler: Ruler) {
        self.ruler = ruler
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isMultipleTouchEnabled = true
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 3)

        angleLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        angleLabel.textColor = UIColor(Esro.indigo)
        angleLabel.textAlignment = .center
        addSubview(angleLabel)

        rotateIcon.tintColor = UIColor(Esro.indigo)
        rotateIcon.contentMode = .scaleAspectFit
        addSubview(rotateIcon)

        let fingers = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.allowedTouchTypes = fingers
        pan.maximumNumberOfTouches = 2
        pan.delegate = self
        addGestureRecognizer(pan)
        let rotation = UIRotationGestureRecognizer(target: self, action: #selector(rotated(_:)))
        rotation.allowedTouchTypes = fingers
        rotation.delegate = self
        addGestureRecognizer(rotation)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
        doubleTap.allowedTouchTypes = fingers
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
        apply()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) wird nicht benutzt")
    }

    func update(_ new: Ruler) {
        guard new != ruler else { return }
        ruler = new
        apply()
    }

    private func apply() {
        transform = .identity
        bounds = CGRect(x: 0, y: 0, width: ruler.length, height: ruler.thickness)
        center = CGPoint(x: ruler.center.x, y: ruler.center.y)
        transform = CGAffineTransform(rotationAngle: ruler.angle)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 10).cgPath

        angleLabel.text = "\(ruler.displayDegrees)°"
        angleLabel.bounds = CGRect(x: 0, y: 0, width: 48, height: 18)
        angleLabel.center = CGPoint(x: bounds.midX, y: bounds.midY + 7)
        // Die Zahl bleibt lesbar, egal wie das Lineal liegt.
        angleLabel.transform = CGAffineTransform(rotationAngle: -ruler.angle)
        rotateIcon.frame = CGRect(x: bounds.maxX - Self.gripWidth + 12, y: bounds.midY - 10, width: 20, height: 20)
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let shape = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 10)
        ctx.setFillColor(UIColor(white: 1, alpha: 0.72).cgColor)
        ctx.addPath(shape.cgPath)
        ctx.fillPath()
        ctx.setStrokeColor(UIColor(Esro.indigo).withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(1)
        ctx.addPath(shape.cgPath)
        ctx.strokePath()

        // Millimeter oben und unten, Zentimeter mit Zahl.
        let mm = CGFloat(PenSettings.pointsPerMillimeter)
        let usable = bounds.width - Self.gripWidth - Self.margin
        let count = Int(usable / mm)
        let ticks = UIColor.black.withAlphaComponent(0.5)
        let numbers: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 8, weight: .medium),
            .foregroundColor: UIColor.black.withAlphaComponent(0.55),
        ]
        ctx.setStrokeColor(ticks.cgColor)
        for index in 0...max(0, count) {
            let x = Self.margin + CGFloat(index) * mm
            let isCentimeter = index % 10 == 0
            let length: CGFloat = isCentimeter ? 11 : index % 5 == 0 ? 7.5 : 4
            ctx.setLineWidth(isCentimeter ? 0.8 : 0.5)
            ctx.move(to: CGPoint(x: x, y: 0.5))
            ctx.addLine(to: CGPoint(x: x, y: length))
            ctx.move(to: CGPoint(x: x, y: bounds.height - 0.5))
            ctx.addLine(to: CGPoint(x: x, y: bounds.height - length))
            ctx.strokePath()
            if isCentimeter {
                let label = "\(index / 10)" as NSString
                let size = label.size(withAttributes: numbers)
                label.draw(at: CGPoint(x: x - size.width / 2, y: 12), withAttributes: numbers)
            }
        }
    }

    // MARK: Gesten

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        // Verschieben und Drehen gleichzeitig – aber nur die eigenen Gesten.
        other.view === self
    }

    private func changed(_ change: (inout Ruler) -> Void) {
        var new = ruler
        change(&new)
        ruler = new
        apply()
        onChange?(new)
    }

    /// Gerade und 45°-Winkel rasten ein.
    private static func snapped(_ angle: Double) -> Double {
        let step = Double.pi / 4
        let nearest = (angle / step).rounded() * step
        return abs(angle - nearest) < 0.03 ? nearest : angle
    }

    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        guard let parent = superview else { return }
        let point = gesture.location(in: parent)
        let centerPoint = CGPoint(x: ruler.center.x, y: ruler.center.y)
        let pointerAngle = Double(atan2(point.y - centerPoint.y, point.x - centerPoint.x))
        switch gesture.state {
        case .began:
            let local = gesture.location(in: self)
            isRotatingWithGrip = gesture.numberOfTouches == 1 && local.x > bounds.maxX - Self.gripWidth
            gripStartAngle = pointerAngle
            gripStartRuler = ruler.angle
        case .changed:
            if isRotatingWithGrip {
                let angle = Self.snapped(gripStartRuler + pointerAngle - gripStartAngle)
                // Spürbar einrasten (auf Geräten mit Vibrationsmotor).
                if angle != ruler.angle, (angle / (.pi / 4)).rounded() * (.pi / 4) == angle {
                    UISelectionFeedbackGenerator().selectionChanged()
                }
                changed { $0.angle = angle }
            } else {
                let move = gesture.translation(in: parent)
                gesture.setTranslation(.zero, in: parent)
                let size = parent.bounds.size
                changed {
                    $0.center.x = min(Double(size.width), max(0, $0.center.x + Double(move.x)))
                    $0.center.y = min(Double(size.height), max(0, $0.center.y + Double(move.y)))
                }
            }
        default:
            isRotatingWithGrip = false
        }
    }

    @objc private func rotated(_ gesture: UIRotationGestureRecognizer) {
        guard gesture.state == .began || gesture.state == .changed else { return }
        let delta = Double(gesture.rotation)
        gesture.rotation = 0
        changed { $0.angle += delta }
    }

    @objc private func doubleTapped() {
        changed { $0.angle = 0 }
    }

    // MARK: Pencil

    // Der Pencil schreibt immer, auch wenn er auf dem Lineal aufsetzt.

    private func pencilTouches(_ touches: Set<UITouch>) -> Set<UITouch> {
        touches.filter { $0.type == .pencil }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let pencil = pencilTouches(touches)
        if !pencil.isEmpty { superview?.touchesBegan(pencil, with: event) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        let pencil = pencilTouches(touches)
        if !pencil.isEmpty { superview?.touchesMoved(pencil, with: event) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let pencil = pencilTouches(touches)
        if !pencil.isEmpty { superview?.touchesEnded(pencil, with: event) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        let pencil = pencilTouches(touches)
        if !pencil.isEmpty { superview?.touchesCancelled(pencil, with: event) }
    }
}
