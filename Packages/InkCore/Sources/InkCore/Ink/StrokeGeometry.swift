import Foundation

/// Aus Stiftpunkten wird eine gefüllte Form mit wechselnder Breite.
///
/// Ablauf:
/// 1. Glätten ("streamline"): jeder Punkt läuft dem Stift ein Stück hinterher
///    → kein Zittern, ruhige Kurven.
/// 2. Gleichmäßig verteilen: höchstens alle `spacing` Punkte ein Punkt
///    → auch schnelle Striche bekommen runde statt eckiger Kurven.
/// 3. Breite je Punkt aus Druck, Tempo, Neigung und Verjüngung an den Enden.
/// 4. Umriss: links hin, rechts zurück, dazu runde (oder flache) Enden.
///
/// Eigene Umsetzung; die Idee "Breite entlang der Linie, dann Umriss füllen"
/// ist das übliche Vorgehen bei digitaler Tinte.
public enum StrokeGeometry {

    // MARK: 1. Glätten

    public static func smoothed(_ samples: [StrokeSample], amount: Double) -> [StrokeSample] {
        guard samples.count > 2, amount > 0 else { return samples }
        let follow = 1 - min(0.95, max(0, amount)) * 0.85 // Anteil, um den der Punkt dem Stift folgt
        var result = [samples[0]]
        result.reserveCapacity(samples.count)
        var current = samples[0].location
        for sample in samples.dropFirst().dropLast() {
            current = current.lerp(to: sample.location, follow)
            var s = sample
            s.location = current
            result.append(s)
        }
        result.append(samples[samples.count - 1]) // Das Ende liegt genau am Stift.
        return result
    }

    // MARK: 2. Gleichmäßig verteilen

    public static func resampled(_ samples: [StrokeSample], spacing: Double) -> [StrokeSample] {
        guard samples.count > 1, spacing > 0 else { return samples }
        var result = [samples[0]]
        for (a, b) in zip(samples, samples.dropFirst()) {
            let d = a.location.distance(to: b.location)
            if d > spacing {
                let steps = Int((d / spacing).rounded(.up))
                for step in 1..<steps {
                    result.append(a.lerp(to: b, Double(step) / Double(steps)))
                }
            }
            if d > 0.01 || result.count == 1 {
                result.append(b)
            }
        }
        return result
    }

    // MARK: 3. Breite

    public static func widths(for samples: [StrokeSample], pen: PenKind, baseWidth: Double) -> [Double] {
        let style = pen.style
        let n = samples.count
        guard n > 0 else { return [] }

        // Weglänge vom Anfang bis zu jedem Punkt (für die Verjüngung)
        var along = [Double](repeating: 0, count: n)
        for i in 1..<max(1, n) {
            along[i] = along[i - 1] + samples[i].location.distance(to: samples[i - 1].location)
        }
        let total = along[n - 1]

        var raw = [Double](repeating: baseWidth, count: n)
        for i in 0..<n {
            let s = samples[i]

            // Tempo in Punkten pro Sekunde (aus den Nachbarn)
            let a = samples[max(0, i - 1)], b = samples[min(n - 1, i + 1)]
            let dt = max(0.004, b.time - a.time)
            let speed = a.location.distance(to: b.location) / dt
            let thin = 1 - style.thinning * min(1, speed / 1500)

            let pressure = 1 + style.pressureInfluence * (s.pressure - 0.5) * 1.2
            let flatness = 1 - max(0, min(1, s.altitude / (.pi / 2))) // 0 = senkrecht, 1 = flach
            let tilt = 1 + style.tiltInfluence * flatness * 2

            var taper = 1.0
            if style.taperStart > 0 { taper = min(taper, 0.3 + 0.7 * min(1, along[i] / style.taperStart)) }
            if style.taperEnd > 0 { taper = min(taper, 0.3 + 0.7 * min(1, (total - along[i]) / style.taperEnd)) }

            raw[i] = max(baseWidth * 0.15, baseWidth * thin * pressure * tilt * taper)
        }

        // Sanft glätten, damit die Breite nicht springt
        guard n > 2 else { return raw }
        var result = raw
        for i in 1..<(n - 1) {
            result[i] = (raw[i - 1] + 2 * raw[i] + raw[i + 1]) / 4
        }
        return result
    }

    // MARK: 4. Umriss

    /// Die Punkte, die tatsächlich gezeichnet werden (geglättet und verteilt).
    public static func centerline(for stroke: Stroke) -> [StrokeSample] {
        let smooth = smoothed(stroke.samples, amount: stroke.pen.style.smoothing)
        return resampled(smooth, spacing: max(1, stroke.width * 0.5))
    }

    /// Geschlossenes Polygon, das gefüllt den Strich ergibt.
    public static func outline(for stroke: Stroke) -> [InkPoint] {
        let line = centerline(for: stroke)
        guard let first = line.first else { return [] }
        let widths = widths(for: line, pen: stroke.pen, baseWidth: stroke.width)
        let roundCaps = stroke.pen.style.roundCaps

        // Nur ein Punkt (Tippen) → ein Punkt bzw. ein Quadrat beim Marker
        let isDot = line.count < 2 || line.allSatisfy { $0.location.distance(to: first.location) < 0.5 }
        if isDot {
            let r = max(widths.max() ?? stroke.width, stroke.width * 0.6) / 2
            if roundCaps {
                return circle(around: first.location, radius: r, segments: 16)
            }
            let c = first.location
            return [InkPoint(c.x - r, c.y - r * 0.5), InkPoint(c.x + r, c.y - r * 0.5),
                    InkPoint(c.x + r, c.y + r * 0.5), InkPoint(c.x - r, c.y + r * 0.5)]
        }

        var left: [InkPoint] = []
        var right: [InkPoint] = []
        left.reserveCapacity(line.count)
        right.reserveCapacity(line.count)
        for i in 0..<line.count {
            let prev = line[max(0, i - 1)].location
            let next = line[min(line.count - 1, i + 1)].location
            var normal = (next - prev).perpendicular.normalized
            if normal == .zero { normal = InkPoint(0, 1) }
            let half = widths[i] / 2
            left.append(line[i].location + normal * half)
            right.append(line[i].location - normal * half)
        }

        var polygon = left
        if roundCaps {
            polygon += cap(from: left[left.count - 1], to: right[right.count - 1], around: line[line.count - 1].location)
        }
        polygon += right.reversed()
        if roundCaps {
            polygon += cap(from: right[0], to: left[0], around: line[0].location)
        }
        return polygon
    }

    /// Halbkreis von `a` nach `b` um `center` (außen herum).
    static func cap(from a: InkPoint, to b: InkPoint, around center: InkPoint, segments: Int = 6) -> [InkPoint] {
        let r = a.distance(to: center)
        guard r > 0.01 else { return [] }
        let start = atan2(a.y - center.y, a.x - center.x)
        var points: [InkPoint] = []
        for step in 1..<segments {
            // Von a aus eine halbe Drehung (π) im Uhrzeigersinn nach b
            let angle = start - Double.pi * Double(step) / Double(segments)
            points.append(InkPoint(center.x + r * cos(angle), center.y + r * sin(angle)))
        }
        _ = b
        return points
    }

    static func circle(around c: InkPoint, radius r: Double, segments: Int) -> [InkPoint] {
        (0..<segments).map { i in
            let angle = Double(i) / Double(segments) * 2 * .pi
            return InkPoint(c.x + r * cos(angle), c.y + r * sin(angle))
        }
    }

    // MARK: Abstände (für Radierer & Co.)

    /// Abstand von `p` zur Strecke a–b.
    public static func distance(from p: InkPoint, toSegment a: InkPoint, _ b: InkPoint) -> Double {
        let ab = b - a
        let len2 = ab.dot(ab)
        guard len2 > 0 else { return p.distance(to: a) }
        let t = max(0, min(1, (p - a).dot(ab) / len2))
        return p.distance(to: a + ab * t)
    }

    /// Länge eines Linienzugs.
    public static func pathLength(_ points: [InkPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }
}
