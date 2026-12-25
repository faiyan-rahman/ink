import Foundation

/// Einstellungen, die der Benutzer pro Stift wählt.
///
/// Sie werden beim Schreiben in den Strich "eingebacken" (Breite, geglättete
/// Punkte, angepasster Druck). So sieht ein alter Strich auch dann gleich aus,
/// wenn man die Einstellungen später ändert.
public struct PenSettings: Hashable, Codable, Sendable {
    /// Strichstärke in Millimetern.
    public var widthMillimeters: Double
    /// 0…1: zusätzliche Glättung – ruhigere Linien, aber etwas träger.
    public var stabilization: Double
    /// 0…1: 1 = Druck wirkt normal, 0 = Druck wird ignoriert.
    public var pressureSensitivity: Double

    public init(widthMillimeters: Double, stabilization: Double = 0.3, pressureSensitivity: Double = 1) {
        self.widthMillimeters = widthMillimeters
        self.stabilization = stabilization
        self.pressureSensitivity = pressureSensitivity
    }

    /// 1 mm in Punkten (1 Punkt = 1/72 Zoll).
    public static let pointsPerMillimeter = 72.0 / 25.4

    public var widthPoints: Double {
        widthMillimeters * Self.pointsPerMillimeter
    }

    public static func widthRange(for pen: PenKind) -> ClosedRange<Double> {
        pen == .highlighter ? 2...10 : 0.1...2.0
    }

    public static func defaults(for pen: PenKind) -> PenSettings {
        switch pen {
        case .ballpoint: PenSettings(widthMillimeters: 0.5)
        case .fountain: PenSettings(widthMillimeters: 0.7)
        case .pencil: PenSettings(widthMillimeters: 0.5, stabilization: 0.2)
        case .highlighter: PenSettings(widthMillimeters: 5, stabilization: 0.5)
        }
    }

    /// Stiftpunkte für diesen Stift vorbereiten (Druck anpassen, glätten).
    public func prepared(_ samples: [StrokeSample]) -> [StrokeSample] {
        var result = samples
        let sensitivity = max(0, min(1, pressureSensitivity))
        if sensitivity < 1 {
            for i in result.indices {
                result[i].pressure = 0.5 + (result[i].pressure - 0.5) * sensitivity
            }
        }
        if stabilization > 0 {
            result = StrokeGeometry.smoothed(result, amount: min(1, stabilization))
        }
        return result
    }
}
