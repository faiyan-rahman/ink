import Foundation

/// Ein Messpunkt des Stifts.
public struct StrokeSample: Hashable, Sendable {
    public var location: InkPoint
    /// 0…1. Finger und Maus liefern keinen Druck → 0,5.
    public var pressure: Double
    /// Neigung des Stifts: π/2 = senkrecht, 0 = flach auf dem Glas.
    public var altitude: Double
    /// Richtung, in die der Stift geneigt ist (Radiant).
    public var azimuth: Double
    /// Sekunden seit Beginn des Strichs.
    public var time: Double

    public init(location: InkPoint, pressure: Double = 0.5, altitude: Double = .pi / 2, azimuth: Double = 0, time: Double = 0) {
        self.location = location
        self.pressure = pressure
        self.altitude = altitude
        self.azimuth = azimuth
        self.time = time
    }

    public init(_ x: Double, _ y: Double, pressure: Double = 0.5, time: Double = 0) {
        self.init(location: InkPoint(x, y), pressure: pressure, time: time)
    }

    /// Zwischenwert (für gleichmäßige Abstände).
    func lerp(to other: StrokeSample, _ t: Double) -> StrokeSample {
        StrokeSample(
            location: location.lerp(to: other.location, t),
            pressure: pressure + (other.pressure - pressure) * t,
            altitude: altitude + (other.altitude - altitude) * t,
            azimuth: azimuth + (other.azimuth - azimuth) * t,
            time: time + (other.time - time) * t)
    }
}

/// Die Stifte. Eigene Charaktere statt Kopien anderer Apps.
public enum PenKind: String, CaseIterable, Codable, Sendable {
    /// Füller: reagiert stark auf Druck und Tempo, Anfang und Ende laufen spitz aus.
    case fountain
    /// Kugelschreiber: fast gleichmäßige Linie.
    case ballpoint
    /// Bleistift: flach gehalten wird er breiter (wie eine Bleistiftflanke).
    case pencil
    /// Textmarker: breit, durchscheinend, flache Enden.
    case highlighter

    public var displayName: String {
        switch self {
        case .fountain: "Füller"
        case .ballpoint: "Kugelschreiber"
        case .pencil: "Bleistift"
        case .highlighter: "Textmarker"
        }
    }

    public var style: PenStyle {
        switch self {
        case .fountain:
            PenStyle(thinning: 0.6, pressureInfluence: 0.75, tiltInfluence: 0, taperStart: 8, taperEnd: 14,
                     smoothing: 0.5, opacity: 1, multiplies: false, roundCaps: true, defaultWidth: 2.6)
        case .ballpoint:
            PenStyle(thinning: 0.1, pressureInfluence: 0.25, tiltInfluence: 0, taperStart: 2, taperEnd: 2,
                     smoothing: 0.45, opacity: 1, multiplies: false, roundCaps: true, defaultWidth: 2.0)
        case .pencil:
            PenStyle(thinning: 0.2, pressureInfluence: 0.5, tiltInfluence: 0.8, taperStart: 4, taperEnd: 4,
                     smoothing: 0.35, opacity: 0.85, multiplies: false, roundCaps: true, defaultWidth: 1.8)
        case .highlighter:
            PenStyle(thinning: 0, pressureInfluence: 0, tiltInfluence: 0, taperStart: 0, taperEnd: 0,
                     smoothing: 0.6, opacity: 0.35, multiplies: true, roundCaps: false, defaultWidth: 14)
        }
    }
}

/// Wie sich ein Stift verhält.
public struct PenStyle: Hashable, Sendable {
    /// 0…1: wie stark schnelle Bewegungen die Linie dünner machen.
    public var thinning: Double
    /// 0…1: wie stark der Druck die Breite ändert.
    public var pressureInfluence: Double
    /// 0…1: wie stark ein flach gehaltener Stift die Linie verbreitert.
    public var tiltInfluence: Double
    /// Länge (in Punkten), über die Anfang bzw. Ende spitz zulaufen.
    public var taperStart: Double
    public var taperEnd: Double
    /// 0…1: Stärke der Glättung (mehr = ruhiger, aber träger).
    public var smoothing: Double
    public var opacity: Double
    /// Farbe multiplizieren statt überdecken (Textmarker).
    public var multiplies: Bool
    public var roundCaps: Bool
    public var defaultWidth: Double
}

/// Ein Strich auf einer Seite.
public struct Stroke: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var pen: PenKind
    public var color: InkColor
    /// Grundbreite in Punkten.
    public var width: Double
    public var samples: [StrokeSample]

    public init(id: UUID = UUID(), pen: PenKind, color: InkColor, width: Double? = nil, samples: [StrokeSample] = []) {
        self.id = id
        self.pen = pen
        self.color = color
        self.width = width ?? pen.style.defaultWidth
        self.samples = samples
    }

    public var points: [InkPoint] { samples.map(\.location) }

    /// Fläche, die der Strich höchstens bedeckt (inklusive Breite).
    public var bounds: InkRect {
        InkRect(around: points).insetBy(-maxHalfWidth)
    }

    /// Obergrenze für die halbe Breite (Druck/Neigung können verbreitern).
    var maxHalfWidth: Double {
        let s = pen.style
        return width * (1 + s.pressureInfluence * 0.6) * (1 + s.tiltInfluence * 2) / 2 + 1
    }

    /// Verschoben/gedreht/skaliert (Lasso).
    public func transformed(_ transform: InkTransform) -> Stroke {
        var copy = self
        copy.samples = samples.map { sample in
            var moved = sample
            moved.location = transform.apply(sample.location)
            return moved
        }
        copy.width = width * transform.lengthScale
        return copy
    }
}
