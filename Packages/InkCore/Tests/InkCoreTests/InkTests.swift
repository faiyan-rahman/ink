import Foundation
import Testing
@testable import InkCore

/// Hilfen: Striche aus Formeln bauen.
enum InkFixture {
    static func samples(_ n: Int, duration: Double = 1, _ f: (Double) -> InkPoint) -> [StrokeSample] {
        (0..<n).map { i in
            let t = Double(i) / Double(n - 1)
            return StrokeSample(location: f(t), pressure: 0.5, time: t * duration)
        }
    }

    static func line(from a: InkPoint, to b: InkPoint, n: Int = 40, duration: Double = 0.5) -> [StrokeSample] {
        samples(n, duration: duration) { a.lerp(to: b, $0) }
    }

    static func points(_ n: Int, _ f: (Double) -> InkPoint) -> [InkPoint] {
        (0..<n).map { f(Double($0) / Double(n - 1)) }
    }

    /// Freihand-Linienzug durch Ecken, mit leichtem Zittern.
    static func wobbly(through corners: [InkPoint], perSide: Int = 25, noise: Double = 1.5) -> [InkPoint] {
        var result: [InkPoint] = []
        var k = 0.0
        for (a, b) in zip(corners, corners.dropFirst()) {
            for i in 0..<perSide {
                let t = Double(i) / Double(perSide)
                k += 1
                let p = a.lerp(to: b, t)
                result.append(InkPoint(p.x + sin(k * 1.7) * noise, p.y + cos(k * 2.3) * noise))
            }
        }
        if let last = corners.last { result.append(last) }
        return result
    }
}

@Suite("Tinte: Geometrie")
struct StrokeGeometryTests {

    @Test("Glätten lässt Anfang und Ende am Stift und beruhigt Zacken")
    func smoothing() throws {
        let zigzag = InkFixture.samples(30) { t in InkPoint(t * 100, Int((t * 29).rounded()) % 2 == 0 ? 0 : 6) }
        let smooth = StrokeGeometry.smoothed(zigzag, amount: 0.5)
        #expect(smooth.first?.location == zigzag.first?.location)
        #expect(smooth.last?.location == zigzag.last?.location)
        let inner = smooth.dropFirst(5).dropLast(5).map(\.location.y)
        let highest = try #require(inner.max())
        let lowest = try #require(inner.min())
        #expect(highest - lowest < 4)
    }

    @Test("Gleichmäßig verteilt: kein Abstand größer als erlaubt")
    func resampling() {
        let sparse = [StrokeSample(0, 0), StrokeSample(100, 0), StrokeSample(100, 50)]
        let dense = StrokeGeometry.resampled(sparse, spacing: 5)
        for (a, b) in zip(dense, dense.dropFirst()) {
            #expect(a.location.distance(to: b.location) <= 5.0001)
        }
        #expect(dense.last?.location == InkPoint(100, 50))
    }

    @Test("Füller: schnelle Striche sind dünner als langsame")
    func fountainThinsWithSpeed() {
        let slow = InkFixture.line(from: .zero, to: InkPoint(200, 0), n: 60, duration: 2)
        let fast = InkFixture.line(from: .zero, to: InkPoint(200, 0), n: 60, duration: 0.1)
        let wSlow = StrokeGeometry.widths(for: slow, pen: .fountain, baseWidth: 3)
        let wFast = StrokeGeometry.widths(for: fast, pen: .fountain, baseWidth: 3)
        #expect(wFast[30] < wSlow[30] * 0.7)
    }

    @Test("Kugelschreiber bleibt fast gleich breit")
    func ballpointIsSteady() {
        let fast = InkFixture.line(from: .zero, to: InkPoint(200, 0), n: 60, duration: 0.1)
        let widths = Array(StrokeGeometry.widths(for: fast, pen: .ballpoint, baseWidth: 2)[10..<50])
        let ratio = (widths.max() ?? 1) / (widths.min() ?? 1)
        #expect(ratio < 1.05)
    }

    @Test("Füller läuft an den Enden spitz aus")
    func taper() {
        let line = InkFixture.line(from: .zero, to: InkPoint(200, 0), n: 100, duration: 2)
        let w = StrokeGeometry.widths(for: line, pen: .fountain, baseWidth: 3)
        #expect(w[0] < w[50] * 0.6)
        #expect(w[99] < w[50] * 0.6)
    }

    @Test("Bleistift: flach gehalten wird er breiter")
    func pencilTilt() {
        let upright = InkFixture.line(from: .zero, to: InkPoint(200, 0), n: 100, duration: 2)
        var flat = upright
        for i in flat.indices { flat[i].altitude = 0.2 }
        let wUp = StrokeGeometry.widths(for: upright, pen: .pencil, baseWidth: 2)[50]
        let wFlat = StrokeGeometry.widths(for: flat, pen: .pencil, baseWidth: 2)[50]
        #expect(wFlat > wUp * 1.5)
    }

    @Test("Umriss umschließt die Linie, runde Enden ragen etwas über")
    func outline() {
        let stroke = Stroke(pen: .ballpoint, color: .ink, width: 4,
                            samples: InkFixture.line(from: InkPoint(10, 10), to: InkPoint(110, 10)))
        let outline = StrokeGeometry.outline(for: stroke)
        #expect(outline.count > 20)
        #expect(Lasso.contains(outline, InkPoint(60, 10)))
        #expect(!Lasso.contains(outline, InkPoint(60, 30)))
        let box = InkRect(around: outline)
        #expect(box.minX < 10)
        #expect(box.maxX > 110)
    }

    @Test("Ein Tipper ergibt einen Punkt")
    func dot() {
        let stroke = Stroke(pen: .fountain, color: .ink, width: 3, samples: [StrokeSample(50, 50)])
        let outline = StrokeGeometry.outline(for: stroke)
        #expect(outline.count == 16)
        #expect(Lasso.contains(outline, InkPoint(50, 50)))
    }
}

@Suite("Tinte: Werkzeuge")
struct InkToolTests {
    let horizontal = Stroke(pen: .ballpoint, color: .ink, width: 2,
                            samples: InkFixture.line(from: InkPoint(0, 100), to: InkPoint(200, 100)))
    let vertical = Stroke(pen: .ballpoint, color: .ink, width: 2,
                          samples: InkFixture.line(from: InkPoint(300, 0), to: InkPoint(300, 200)))

    @Test("Strich-Radierer trifft nur berührte Striche")
    func strokeEraser() {
        let hit = Eraser.strokesHit([horizontal, vertical], along: [InkPoint(100, 90), InkPoint(100, 110)], radius: 6)
        #expect(hit == [horizontal.id])
    }

    @Test("Schnell bewegter Radierer überspringt nichts")
    func fastEraser() {
        let hit = Eraser.strokesHit([horizontal], along: [InkPoint(50, 0), InkPoint(50, 200)], radius: 4)
        #expect(hit.contains(horizontal.id))
    }

    @Test("Punkt-Radierer teilt einen Strich in zwei Teile")
    func partialEraser() throws {
        let pieces = try #require(Eraser.erase(horizontal, along: [InkPoint(100, 100)], radius: 8))
        #expect(pieces.count == 2)
        #expect(pieces.allSatisfy { $0.id != horizontal.id })
        let leftEnd = try #require(pieces.first?.points.last)
        #expect(leftEnd.x < 92)
    }

    @Test("Radierer weit weg → Strich bleibt unberührt")
    func eraserMiss() {
        let result = Eraser.erase(horizontal, along: [InkPoint(100, 300)], radius: 8)
        #expect(result == nil)
    }

    @Test("Lasso wählt umkreiste Striche")
    func lasso() {
        let loop = [InkPoint(-10, 80), InkPoint(210, 80), InkPoint(210, 120), InkPoint(-10, 120)]
        #expect(Lasso.select([horizontal, vertical], lasso: loop) == [horizontal.id])
    }

    @Test("Lasso: zur Hälfte umkreist reicht nicht")
    func lassoHalf() {
        let loop = [InkPoint(-10, 80), InkPoint(80, 80), InkPoint(80, 120), InkPoint(-10, 120)]
        #expect(Lasso.select([horizontal], lasso: loop).isEmpty)
    }

    @Test("Verschieben und Skalieren")
    func transform() {
        let moved = horizontal.transformed(.translation(10, 5))
        #expect(moved.points.first == InkPoint(10, 105))
        let scaled = horizontal.transformed(.scale(2, around: .zero))
        #expect(scaled.width == 4)
        #expect(scaled.points.last == InkPoint(400, 200))
    }

    @Test("Drehen um 90°")
    func rotate() {
        let p = InkTransform.rotation(.pi / 2, around: .zero).apply(InkPoint(10, 0))
        #expect(abs(p.x) < 1e-9)
        #expect(abs(p.y - 10) < 1e-9)
    }

    @Test("Lineal: Strich an der Kante rastet ein")
    func rulerSnap() throws {
        let ruler = Ruler(center: InkPoint(300, 400))
        let edge = try #require(ruler.snapEdge(for: InkPoint(250, 365)))
        #expect(edge < 0)
        let projected = ruler.project(InkPoint(320, 350), ontoEdge: edge)
        #expect(abs(projected.y - (400 + edge)) < 1e-9)
        #expect(abs(projected.x - 320) < 1e-9)
        #expect(ruler.snapEdge(for: InkPoint(250, 300)) == nil) // zu weit weg
        #expect(ruler.snapEdge(for: InkPoint(250, 400)) == nil) // mitten auf dem Lineal
    }

    @Test("Lineal zeigt den Winkel in Grad")
    func rulerDegrees() {
        #expect(Ruler(center: .zero, angle: -.pi / 6).displayDegrees == 30)
        #expect(Ruler(center: .zero, angle: .pi / 6).displayDegrees == 330)
    }
}

@Suite("Tinte: Formerkennung")
struct ShapeRecognizerTests {

    @Test("Leicht zittrige Linie → gerade Linie")
    func line() {
        let points = InkFixture.points(60) { t in InkPoint(t * 200, sin(t * 9) * 2) }
        guard case .line = ShapeRecognizer.recognize(points) else {
            Issue.record("Linie nicht erkannt"); return
        }
    }

    @Test("Fast geschlossener Kreis → Kreis")
    func circle() {
        let points = InkFixture.points(80) { t in
            InkPoint(100 + 50 * cos(t * 2 * .pi * 0.97) + sin(t * 40) * 1.5, 100 + 50 * sin(t * 2 * .pi * 0.97))
        }
        guard case .ellipse(_, let rx, let ry) = ShapeRecognizer.recognize(points) else {
            Issue.record("Kreis nicht erkannt"); return
        }
        #expect(rx == ry)
        #expect(abs(rx - 50) < 5)
    }

    @Test("Oval → Ellipse")
    func ellipse() {
        let points = InkFixture.points(90) { t in
            InkPoint(100 + 80 * cos(t * 2 * .pi * 0.96), 100 + 40 * sin(t * 2 * .pi * 0.96) + cos(t * 33) * 1.2)
        }
        guard case .ellipse(_, let rx, let ry) = ShapeRecognizer.recognize(points) else {
            Issue.record("Ellipse nicht erkannt"); return
        }
        #expect(rx > ry * 1.5)
    }

    @Test("Freihand-Rechteck → sauberes Rechteck")
    func rectangle() {
        let points = InkFixture.wobbly(through: [InkPoint(20, 20), InkPoint(180, 20), InkPoint(180, 120), InkPoint(20, 120), InkPoint(22, 26)])
        guard case .polygon(let corners) = ShapeRecognizer.recognize(points) else {
            Issue.record("Rechteck nicht erkannt"); return
        }
        #expect(corners.count == 4)
        #expect(corners[0].y == corners[1].y) // an der Achse ausgerichtet
    }

    @Test("Freihand-Dreieck → Dreieck")
    func triangle() {
        let points = InkFixture.wobbly(through: [InkPoint(100, 20), InkPoint(180, 160), InkPoint(20, 160), InkPoint(96, 26)])
        guard case .polygon(let corners) = ShapeRecognizer.recognize(points) else {
            Issue.record("Dreieck nicht erkannt"); return
        }
        #expect(corners.count == 3)
    }

    @Test("Gekritzel bleibt Gekritzel")
    func scribble() {
        let zigzag = InkFixture.points(120) { t in InkPoint(t * 100, sin(t * 40) * 30) }
        #expect(ShapeRecognizer.recognize(zigzag) == nil)
        let loops = InkFixture.points(150) { t in
            InkPoint(50 + 40 * cos(t * 6.28) + 15 * sin(t * 53), 50 + 40 * sin(t * 6.28) + 15 * cos(t * 41))
        }
        #expect(ShapeRecognizer.recognize(loops) == nil)
    }

    @Test("Erkannte Form lässt sich nachzeichnen")
    func shapePoints() {
        let square = RecognizedShape.polygon([InkPoint(0, 0), InkPoint(10, 0), InkPoint(10, 10), InkPoint(0, 10)])
        let points = square.points(spacing: 2)
        #expect(points.first == points.last) // geschlossen
        #expect(points.count > 16)
    }
}

@Suite("Tinte: Speicherformat")
struct InkCodecTests {

    @Test("Striche überleben Speichern und Laden")
    func roundTrip() throws {
        var samples = InkFixture.line(from: InkPoint(1.5, 2.25), to: InkPoint(300.75, 400.5), n: 20)
        samples[3].pressure = 0.9
        samples[3].altitude = 0.4
        samples[3].azimuth = 2.0
        let strokes = [
            Stroke(pen: .fountain, color: .blue, width: 2.6, samples: samples),
            Stroke(pen: .highlighter, color: .highlightYellow, samples: [StrokeSample(5, 5)]),
        ]
        let decoded = try InkCodec.decode(InkCodec.encode(strokes))
        #expect(decoded.count == 2)
        #expect(decoded[0].id == strokes[0].id)
        #expect(decoded[0].pen == .fountain)
        #expect(decoded[0].color == .blue)
        #expect(abs(decoded[0].width - 2.6) < 0.001)
        #expect(decoded[1].pen == .highlighter)
        for (a, b) in zip(decoded[0].samples, strokes[0].samples) {
            #expect(a.location.distance(to: b.location) < 0.001)
            #expect(abs(a.pressure - b.pressure) < 0.01)
            #expect(abs(a.time - b.time) < 0.001)
        }
        #expect(abs(decoded[0].samples[3].altitude - 0.4) < 0.01)
        #expect(abs(decoded[0].samples[3].azimuth - 2.0) < 0.03)
    }

    @Test("Fremde Datei wird erkannt")
    func notInk() {
        #expect(throws: InkCodec.DecodingError.notAnInkFile) {
            try InkCodec.decode(Data("hallo welt".utf8))
        }
    }

    @Test("Abgeschnittene Datei wird erkannt")
    func truncated() {
        let data = InkCodec.encode([Stroke(pen: .ballpoint, color: .ink, samples: InkFixture.line(from: .zero, to: InkPoint(10, 10)))])
        #expect(throws: InkCodec.DecodingError.truncated) {
            try InkCodec.decode(data.prefix(data.count - 5))
        }
    }
}

@Suite("Tinte: Rückgängig")
struct InkDocumentTests {
    let a = Stroke(pen: .ballpoint, color: .ink, samples: [StrokeSample(1, 1)])
    let b = Stroke(pen: .ballpoint, color: .red, samples: [StrokeSample(2, 2)])

    @Test("Hinzufügen, rückgängig, wiederholen, entfernen")
    func undoRedo() {
        var doc = InkDocument()
        doc.add(a)
        doc.add(b)
        #expect(doc.strokes.map(\.id) == [a.id, b.id])
        doc.undo()
        #expect(doc.strokes.map(\.id) == [a.id])
        #expect(doc.canRedo)
        doc.redo()
        #expect(doc.strokes.count == 2)
        doc.remove(ids: [a.id])
        #expect(doc.strokes.map(\.id) == [b.id])
        doc.undo()
        #expect(doc.strokes.count == 2)
    }

    @Test("Neue Änderung verwirft Wiederholen")
    func newChangeClearsRedo() {
        var doc = InkDocument()
        doc.add(a)
        doc.undo()
        doc.add(b)
        #expect(!doc.canRedo)
    }

    @Test("Eine Radier-Geste ist ein Rückgängig-Schritt")
    func eraseGesture() {
        var doc = InkDocument(strokes: [a, b])
        let idA = a.id, idB = b.id
        doc.checkpoint()
        doc.mutate { strokes in strokes.removeAll { $0.id == idA } }
        doc.mutate { strokes in strokes.removeAll { $0.id == idB } }
        #expect(doc.strokes.isEmpty)
        doc.undo()
        #expect(doc.strokes.count == 2)
        #expect(!doc.canUndo)
    }
}
