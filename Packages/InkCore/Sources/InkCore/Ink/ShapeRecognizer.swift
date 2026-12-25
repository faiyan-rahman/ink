import Foundation

/// Eine erkannte Form: freihand gezeichnet, sauber ersetzt.
/// Idee wie in vielen Zeichen-Apps: Strich zeichnen, am Ende kurz halten.
public enum RecognizedShape: Hashable, Sendable {
    case line(InkPoint, InkPoint)
    case ellipse(center: InkPoint, radiusX: Double, radiusY: Double)
    /// Geschlossenes Vieleck (Dreieck, Viereck) – Ecken in Zeichenreihenfolge.
    case polygon([InkPoint])

    /// Punkte zum Nachzeichnen der sauberen Form.
    public func points(spacing: Double = 3) -> [InkPoint] {
        switch self {
        case .line(let a, let b):
            return Self.segment(a, b, spacing: spacing)
        case .ellipse(let c, let rx, let ry):
            let circumference = 2 * Double.pi * ((rx * rx + ry * ry) / 2).squareRoot()
            let n = max(24, Int(circumference / spacing))
            return (0...n).map { i in
                let t = Double(i) / Double(n) * 2 * .pi - .pi / 2
                return InkPoint(c.x + rx * cos(t), c.y + ry * sin(t))
            }
        case .polygon(let corners):
            guard let first = corners.first else { return [] }
            var result: [InkPoint] = []
            for (a, b) in zip(corners, corners.dropFirst() + [first]) {
                result += Self.segment(a, b, spacing: spacing).dropLast()
            }
            result.append(first)
            return result
        }
    }

    private static func segment(_ a: InkPoint, _ b: InkPoint, spacing: Double) -> [InkPoint] {
        let n = max(1, Int(a.distance(to: b) / spacing))
        return (0...n).map { a.lerp(to: b, Double($0) / Double(n)) }
    }
}

public enum ShapeRecognizer {

    public static func recognize(_ points: [InkPoint]) -> RecognizedShape? {
        guard points.count >= 5, let first = points.first, let last = points.last else { return nil }
        let length = StrokeGeometry.pathLength(points)
        guard length >= 20 else { return nil }
        let chord = first.distance(to: last)

        // Gerade: Start und Ende fast so weit auseinander wie der ganze Weg.
        if chord / length > 0.94 {
            return .line(first, last)
        }

        // Geschlossen? Ende kehrt (ungefähr) zum Anfang zurück.
        let box = InkRect(around: points)
        guard chord < max(0.2 * length, 0.25 * box.diagonal) else { return nil }
        guard box.width > 10, box.height > 10 else { return nil }

        // Ecken finden: Linienzug vereinfachen (Douglas-Peucker).
        let corners = closedCorners(points, epsilon: 0.07 * box.diagonal)
        if corners.count == 3 || corners.count == 4 {
            if corners.count == 4, isAxisAligned(corners) {
                // Rechteck: an den Achsen ausrichten
                let r = InkRect(around: corners)
                return .polygon([InkPoint(r.minX, r.minY), InkPoint(r.maxX, r.minY),
                                 InkPoint(r.maxX, r.maxY), InkPoint(r.minX, r.maxY)])
            }
            return .polygon(corners)
        }

        // Ellipse/Kreis: Abstand zur Mitte (normiert) überall etwa gleich?
        let c = box.center
        let rx = box.width / 2, ry = box.height / 2
        let radii = points.map { p -> Double in
            let dx = (p.x - c.x) / rx, dy = (p.y - c.y) / ry
            return (dx * dx + dy * dy).squareRoot()
        }
        let mean = radii.reduce(0, +) / Double(radii.count)
        let variance = radii.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(radii.count)
        guard variance.squareRoot() / mean < 0.13 else { return nil }

        if abs(rx - ry) / max(rx, ry) < 0.15 {
            let r = (rx + ry) / 2
            return .ellipse(center: c, radiusX: r, radiusY: r) // Kreis
        }
        return .ellipse(center: c, radiusX: rx, radiusY: ry)
    }

    /// Ecken eines geschlossenen Linienzugs.
    static func closedCorners(_ points: [InkPoint], epsilon: Double) -> [InkPoint] {
        // Am weitesten vom Start entfernten Punkt suchen, dort teilen,
        // beide Hälften vereinfachen.
        let start = points[0]
        var farIndex = 0
        var farDist = 0.0
        for (i, p) in points.enumerated() where p.distance(to: start) > farDist {
            farDist = p.distance(to: start)
            farIndex = i
        }
        guard farIndex > 0, farIndex < points.count - 1 else { return [] }
        let firstHalf = simplify(Array(points[0...farIndex]), epsilon: epsilon)
        let secondHalf = simplify(Array(points[farIndex...]) + [start], epsilon: epsilon)
        var corners = firstHalf + secondHalf.dropFirst()
        corners.removeLast() // = Start, doppelt

        // Ecken zusammenfassen, die fast aufeinander liegen
        var merged: [InkPoint] = []
        for p in corners where merged.last.map({ $0.distance(to: p) > epsilon }) ?? true {
            merged.append(p)
        }
        if merged.count > 2, let f = merged.first, let l = merged.last, f.distance(to: l) <= epsilon {
            merged.removeLast()
        }
        return merged
    }

    /// Douglas-Peucker: behält nur Punkte, die weiter als `epsilon` von der Geraden abweichen.
    static func simplify(_ points: [InkPoint], epsilon: Double) -> [InkPoint] {
        guard points.count > 2, let a = points.first, let b = points.last else { return points }
        var maxDist = 0.0
        var index = 0
        for i in 1..<(points.count - 1) {
            let d = StrokeGeometry.distance(from: points[i], toSegment: a, b)
            if d > maxDist {
                maxDist = d
                index = i
            }
        }
        guard maxDist > epsilon else { return [a, b] }
        let left = simplify(Array(points[0...index]), epsilon: epsilon)
        let right = simplify(Array(points[index...]), epsilon: epsilon)
        return left + right.dropFirst()
    }

    /// Alle Kanten etwa waagerecht oder senkrecht (±15°)?
    static func isAxisAligned(_ corners: [InkPoint]) -> Bool {
        guard let first = corners.first else { return false }
        for (a, b) in zip(corners, corners.dropFirst() + [first]) {
            let angle = abs(atan2(b.y - a.y, b.x - a.x)) * 180 / .pi // 0…180
            let off = min(angle, abs(angle - 90), abs(angle - 180))
            if off > 15 { return false }
        }
        return true
    }
}
