import Foundation
import Testing
@testable import InkCore

@Suite("Stift-Einstellungen")
struct PenSettingsTests {

    @Test("Millimeter werden in Punkte umgerechnet")
    func millimeters() {
        let settings = PenSettings(widthMillimeters: 1)
        #expect(abs(settings.widthPoints - 2.8346) < 0.001)
        #expect(PenSettings.widthRange(for: .ballpoint) == 0.1...2.0)
    }

    @Test("Druckempfindlichkeit 0 ignoriert den Druck")
    func noPressure() {
        let samples = [StrokeSample(0, 0, pressure: 0.1), StrokeSample(10, 0, pressure: 0.9)]
        let prepared = PenSettings(widthMillimeters: 0.5, stabilization: 0, pressureSensitivity: 0).prepared(samples)
        #expect(prepared.allSatisfy { $0.pressure == 0.5 })
    }

    @Test("Mehr Stabilisierung = ruhigere Linie")
    func stabilization() {
        let zigzag = (0..<40).map { i in StrokeSample(Double(i) * 3, i % 2 == 0 ? 0 : 6, time: Double(i) * 0.01) }
        func spread(_ samples: [StrokeSample]) -> Double {
            let ys = samples.dropFirst(8).dropLast(8).map(\.location.y)
            return (ys.max() ?? 0) - (ys.min() ?? 0)
        }
        let light = PenSettings(widthMillimeters: 0.5, stabilization: 0.1).prepared(zigzag)
        let strong = PenSettings(widthMillimeters: 0.5, stabilization: 0.9).prepared(zigzag)
        #expect(spread(strong) < spread(light))
    }
}
