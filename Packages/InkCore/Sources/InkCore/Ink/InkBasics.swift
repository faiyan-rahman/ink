import Foundation

// Grundtypen der Zeichen-Engine. Bewusst eigene Typen statt CGPoint & Co.:
// InkCore muss auch unter Linux bauen (Tests), CoreGraphics gibt es dort nicht.
// Die iPad-Seite rechnet beim Zeichnen in CGPoint um.

/// Ein Punkt auf der Seite, in Punkten (1/72 Zoll), Ursprung oben links.
public struct InkPoint: Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = InkPoint(0, 0)

    public static func + (a: InkPoint, b: InkPoint) -> InkPoint { InkPoint(a.x + b.x, a.y + b.y) }
    public static func - (a: InkPoint, b: InkPoint) -> InkPoint { InkPoint(a.x - b.x, a.y - b.y) }
    public static func * (a: InkPoint, s: Double) -> InkPoint { InkPoint(a.x * s, a.y * s) }

    public var length: Double { (x * x + y * y).squareRoot() }

    public func distance(to other: InkPoint) -> Double { (self - other).length }

    public func dot(_ other: InkPoint) -> Double { x * other.x + y * other.y }

    /// Einheitsvektor (oder null, wenn der Vektor null ist).
    public var normalized: InkPoint {
        let l = length
        return l > 0 ? InkPoint(x / l, y / l) : .zero
    }

    /// Um 90° gedreht (nach links, im Uhrzeigersinn-Koordinatensystem des Bildschirms).
    public var perpendicular: InkPoint { InkPoint(-y, x) }

    public func lerp(to other: InkPoint, _ t: Double) -> InkPoint {
        InkPoint(x + (other.x - x) * t, y + (other.y - y) * t)
    }
}

/// Achsenparalleles Rechteck.
public struct InkRect: Hashable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    /// Kleinstes Rechteck um alle Punkte (leer → Nullrechteck).
    public init(around points: [InkPoint]) {
        let first = points.first ?? .zero
        var lowX = first.x, lowY = first.y, highX = first.x, highY = first.y
        for p in points.dropFirst() {
            lowX = min(lowX, p.x)
            lowY = min(lowY, p.y)
            highX = max(highX, p.x)
            highY = max(highY, p.y)
        }
        minX = lowX
        minY = lowY
        maxX = highX
        maxY = highY
    }

    public var width: Double { maxX - minX }
    public var height: Double { maxY - minY }
    public var center: InkPoint { InkPoint((minX + maxX) / 2, (minY + maxY) / 2) }
    public var diagonal: Double { (width * width + height * height).squareRoot() }

    public func insetBy(_ d: Double) -> InkRect {
        InkRect(minX: minX + d, minY: minY + d, maxX: maxX - d, maxY: maxY - d)
    }

    public func contains(_ p: InkPoint) -> Bool {
        p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY
    }

    public func intersects(_ other: InkRect) -> Bool {
        minX <= other.maxX && other.minX <= maxX && minY <= other.maxY && other.minY <= maxY
    }

    public func union(_ other: InkRect) -> InkRect {
        InkRect(minX: min(minX, other.minX), minY: min(minY, other.minY),
                maxX: max(maxX, other.maxX), maxY: max(maxY, other.maxY))
    }
}

/// Affine Abbildung (verschieben, drehen, skalieren) – für das Lasso.
/// x' = a·x + c·y + tx,  y' = b·x + d·y + ty
public struct InkTransform: Hashable, Sendable {
    public var a, b, c, d, tx, ty: Double

    public init(a: Double, b: Double, c: Double, d: Double, tx: Double, ty: Double) {
        self.a = a
        self.b = b
        self.c = c
        self.d = d
        self.tx = tx
        self.ty = ty
    }

    public static let identity = InkTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)

    public static func translation(_ dx: Double, _ dy: Double) -> InkTransform {
        InkTransform(a: 1, b: 0, c: 0, d: 1, tx: dx, ty: dy)
    }

    public static func scale(_ s: Double, around p: InkPoint) -> InkTransform {
        InkTransform(a: s, b: 0, c: 0, d: s, tx: p.x - s * p.x, ty: p.y - s * p.y)
    }

    public static func rotation(_ radians: Double, around p: InkPoint) -> InkTransform {
        let cs = cos(radians), sn = sin(radians)
        return InkTransform(
            a: cs, b: sn, c: -sn, d: cs,
            tx: p.x - cs * p.x + sn * p.y,
            ty: p.y - sn * p.x - cs * p.y)
    }

    /// Erst `self`, dann `other`.
    public func then(_ other: InkTransform) -> InkTransform {
        InkTransform(
            a: other.a * a + other.c * b,
            b: other.b * a + other.d * b,
            c: other.a * c + other.c * d,
            d: other.b * c + other.d * d,
            tx: other.a * tx + other.c * ty + other.tx,
            ty: other.b * tx + other.d * ty + other.ty)
    }

    public func apply(_ p: InkPoint) -> InkPoint {
        InkPoint(a * p.x + c * p.y + tx, b * p.x + d * p.y + ty)
    }

    /// Wie stark Längen im Mittel wachsen (für die Strichbreite).
    public var lengthScale: Double { abs(a * d - b * c).squareRoot() }
}

/// Farbe als 0xRRGGBBAA.
public struct InkColor: Hashable, Codable, Sendable {
    public var rgba: UInt32

    public init(rgba: UInt32) {
        self.rgba = rgba
    }

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        func byte(_ v: Double) -> UInt32 { UInt32(max(0, min(255, (v * 255).rounded()))) }
        rgba = byte(red) << 24 | byte(green) << 16 | byte(blue) << 8 | byte(alpha)
    }

    public var red: Double { Double((rgba >> 24) & 0xFF) / 255 }
    public var green: Double { Double((rgba >> 16) & 0xFF) / 255 }
    public var blue: Double { Double((rgba >> 8) & 0xFF) / 255 }
    public var alpha: Double { Double(rgba & 0xFF) / 255 }

    // Standardfarben der Werkzeugleiste (wie im Prototyp).
    public static let ink = InkColor(rgba: 0x111320FF)
    public static let blue = InkColor(rgba: 0x2F55D4FF)
    public static let red = InkColor(rgba: 0xD2443CFF)
    public static let green = InkColor(rgba: 0x2E8B57FF)
    public static let violet = InkColor(rgba: 0x8A5CF6FF)
    public static let highlightYellow = InkColor(rgba: 0xF2E15AFF)
}
