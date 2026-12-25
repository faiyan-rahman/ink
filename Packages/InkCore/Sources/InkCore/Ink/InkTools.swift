import Foundation

// MARK: - Radierer

public enum Eraser {
    /// Strich-Radierer: alle Striche, die der Radierer auf seinem Weg berührt.
    /// `path` = die Radierer-Positionen seit dem letzten Aufruf (mind. ein Punkt).
    public static func strokesHit(_ strokes: [Stroke], along path: [InkPoint], radius: Double) -> Set<UUID> {
        let probes = densified(path, step: max(1, radius / 2))
        var hit = Set<UUID>()
        for stroke in strokes {
            let bounds = stroke.bounds.insetBy(-radius)
            let reach = radius + stroke.width / 2
            let candidates = probes.filter { bounds.contains($0) }
            guard !candidates.isEmpty else { continue }
            if touches(stroke, probes: candidates, reach: reach) {
                hit.insert(stroke.id)
            }
        }
        return hit
    }

    /// Punkt-Radierer: schneidet heraus, was unter dem Radierer liegt.
    /// `nil` = Strich nicht berührt. Sonst die übrig gebliebenen Teile (evtl. keiner).
    public static func erase(_ stroke: Stroke, along path: [InkPoint], radius: Double) -> [Stroke]? {
        let probes = densified(path, step: max(1, radius / 2))
        let reach = radius + stroke.width / 2
        let bounds = stroke.bounds.insetBy(-radius)
        guard probes.contains(where: { bounds.contains($0) }) else { return nil }

        let dense = StrokeGeometry.resampled(stroke.samples, spacing: max(1, radius / 2))
        let erased = dense.map { sample in
            probes.contains { $0.distance(to: sample.location) <= reach }
        }
        guard erased.contains(true) else { return nil }

        var pieces: [Stroke] = []
        var run: [StrokeSample] = []
        func flush() {
            if run.count >= 2 {
                pieces.append(Stroke(pen: stroke.pen, color: stroke.color, width: stroke.width, samples: run))
            }
            run = []
        }
        for (sample, gone) in zip(dense, erased) {
            if gone { flush() } else { run.append(sample) }
        }
        flush()
        return pieces
    }

    private static func touches(_ stroke: Stroke, probes: [InkPoint], reach: Double) -> Bool {
        let points = stroke.points
        if points.count == 1 {
            return probes.contains { $0.distance(to: points[0]) <= reach }
        }
        for (a, b) in zip(points, points.dropFirst()) {
            for p in probes where StrokeGeometry.distance(from: p, toSegment: a, b) <= reach {
                return true
            }
        }
        return false
    }

    /// Füllt Lücken, damit auch ein schnell bewegter Radierer nichts überspringt.
    static func densified(_ path: [InkPoint], step: Double) -> [InkPoint] {
        guard var last = path.first else { return [] }
        var result = [last]
        for p in path.dropFirst() {
            let d = last.distance(to: p)
            if d > step {
                let n = Int((d / step).rounded(.up))
                for i in 1..<n { result.append(last.lerp(to: p, Double(i) / Double(n))) }
            }
            result.append(p)
            last = p
        }
        return result
    }
}

// MARK: - Lasso

public enum Lasso {
    /// Liegt `p` innerhalb des (geschlossenen) Polygons? Strahl-Methode.
    public static func contains(_ polygon: [InkPoint], _ p: InkPoint) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let a = polygon[i], b = polygon[j]
            if (a.y > p.y) != (b.y > p.y) {
                let x = (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x
                if p.x < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    /// Ausgewählt ist ein Strich, wenn mindestens `threshold` seiner Punkte
    /// in der Schlinge liegen (so muss man nicht haargenau umkreisen).
    public static func select(_ strokes: [Stroke], lasso: [InkPoint], threshold: Double = 0.6) -> Set<UUID> {
        guard lasso.count >= 3 else { return [] }
        let area = InkRect(around: lasso)
        var selected = Set<UUID>()
        for stroke in strokes where stroke.bounds.intersects(area) {
            let points = stroke.points
            guard !points.isEmpty else { continue }
            let inside = points.filter { contains(lasso, $0) }.count
            if Double(inside) / Double(points.count) >= threshold {
                selected.insert(stroke.id)
            }
        }
        return selected
    }
}

// MARK: - Lineal

/// Ein Lineal auf der Seite. Beginnt ein Strich nah an einer Kante,
/// läuft er exakt an ihr entlang.
public struct Ruler: Hashable, Sendable {
    public var center: InkPoint
    /// Drehung in Radiant (0 = waagerecht).
    public var angle: Double
    public var length: Double
    public var thickness: Double
    /// Wie nah (in Punkten) ein Strich an der Kante beginnen muss.
    public var snapDistance: Double

    public init(center: InkPoint, angle: Double = 0, length: Double = 520, thickness: Double = 60, snapDistance: Double = 24) {
        self.center = center
        self.angle = angle
        self.length = length
        self.thickness = thickness
        self.snapDistance = snapDistance
    }

    var direction: InkPoint { InkPoint(cos(angle), sin(angle)) }
    var normal: InkPoint { InkPoint(-sin(angle), cos(angle)) }

    /// Winkel in ganzen Grad, wie er auf dem Lineal angezeigt wird (0…359).
    public var displayDegrees: Int {
        let degrees = Int((-angle * 180 / .pi).rounded()) % 360
        return degrees < 0 ? degrees + 360 : degrees
    }

    /// Kante, an der ein Strich einrasten soll – oder `nil`.
    /// Ergebnis: Abstand der Kante von der Mittellinie (negativ = obere Kante).
    public func snapEdge(for point: InkPoint) -> Double? {
        let rel = point - center
        let along = rel.dot(direction)
        let across = rel.dot(normal)
        guard abs(along) <= length / 2 + snapDistance else { return nil }
        let half = thickness / 2
        for edge in [-half, half] where abs(across - edge) <= snapDistance && abs(across) >= half - 1 {
            // Etwas Abstand, damit die Tinte an der Kante liegt, nicht darunter.
            return edge + (edge < 0 ? -1.5 : 1.5)
        }
        return nil
    }

    /// Punkt auf die Kante legen.
    public func project(_ point: InkPoint, ontoEdge edge: Double) -> InkPoint {
        let along = (point - center).dot(direction)
        return center + direction * along + normal * edge
    }

    /// Liegt der Punkt auf dem Lineal selbst (zum Greifen/Verschieben)?
    public func contains(_ point: InkPoint) -> Bool {
        let rel = point - center
        return abs(rel.dot(direction)) <= length / 2 && abs(rel.dot(normal)) <= thickness / 2
    }
}
