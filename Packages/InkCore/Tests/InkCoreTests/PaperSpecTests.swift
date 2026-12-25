import Foundation
import Testing
@testable import InkCore

@Suite("Papier & Formate")
struct PaperSpecTests {

    @Test("A4 hat die richtige Größe, quer ist gedreht")
    func a4() {
        let portrait = PageFormat.a4.size(landscape: false)
        #expect(portrait.width == 595.28)
        #expect(portrait.height == 841.89)
        let landscape = PageFormat.a4.size(landscape: true)
        #expect(landscape.width == 841.89)
        let square = PageFormat.square.size(landscape: true)
        #expect(square.width == square.height) // Quadrat dreht nicht
    }

    @Test("Speichern und Lesen ergibt dasselbe Papier", arguments: PaperPattern.allCases)
    func roundTrip(_ pattern: PaperPattern) {
        for color in PaperColor.allCases {
            for format in PageFormat.allCases {
                let spec = PaperSpec(pattern: pattern, color: color, format: format, landscape: true)
                #expect(PaperSpec(encoded: spec.encoded) == spec)
            }
        }
    }

    @Test("Alte Vorlagen werden verstanden (damals immer A4)")
    func legacy() {
        let old = PaperSpec(encoded: "stars")
        #expect(old.pattern == .dotted)
        #expect(old.color == .white)
        #expect(old.format == .a4)
        #expect(PaperSpec(encoded: "unsinn").pattern == .dotted)
    }

    @Test("Breitbild kann nicht zusätzlich quer sein")
    func widescreen() {
        let spec = PaperSpec(format: .widescreen, landscape: true)
        #expect(spec.landscape == false)
        #expect(spec.pageSize.width == 816)
    }
}
