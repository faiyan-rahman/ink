import InkCore
import SwiftUI

/// Jeder Ordner ist ein Planet, Unterordner kreisen als Monde um ihn.
/// Der Planetentyp steht in `Folder.icon` als "planet:<typ>".
enum PlanetKind: String, CaseIterable, Identifiable, Sendable {
    case ring, mars, ocean, gas, ice, lava, crystal

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ring: "Ringplanet"
        case .mars: "Roter Planet"
        case .ocean: "Ozeanwelt"
        case .gas: "Gasriese"
        case .ice: "Eismond"
        case .lava: "Lavawelt"
        case .crystal: "Amethyst"
        }
    }

    /// Hell (Lichtseite), Mitte, dunkel (Schattenseite).
    var palette: (Color, Color, Color) {
        switch self {
        case .ring: (Color(hex: 0xFFF1CF), Color(hex: 0xE2B46E), Color(hex: 0x7E5428))
        case .mars: (Color(hex: 0xFFB890), Color(hex: 0xE0603A), Color(hex: 0x6E1F12))
        case .ocean: (Color(hex: 0xB5EAFF), Color(hex: 0x2F8FE0), Color(hex: 0x0C2F6B))
        case .gas: (Color(hex: 0xFFE3C8), Color(hex: 0xD98B5F), Color(hex: 0x5E2F22))
        case .ice: (Color(hex: 0xFFFFFF), Color(hex: 0xC4E8F6), Color(hex: 0x4F86AA))
        case .lava: (Color(hex: 0x6B4646), Color(hex: 0x2C181A), Color(hex: 0x0E0606))
        case .crystal: (Color(hex: 0xEEDDFF), Color(hex: 0x9B6BF2), Color(hex: 0x2E1670))
        }
    }

    var glow: Color {
        switch self {
        case .ring: Color(hex: 0xF6C77A)
        case .mars: Color(hex: 0xFF7A50)
        case .ocean: Color(hex: 0x5CC0FF)
        case .gas: Color(hex: 0xFFB489)
        case .ice: Color(hex: 0xCFF3FF)
        case .lava: Color(hex: 0xFF6A2A)
        case .crystal: Color(hex: 0xB48CFF)
        }
    }

    /// Sekunden für eine "Umdrehung" der Oberfläche.
    var rotationPeriod: Double {
        switch self {
        case .ring: 60
        case .mars: 45
        case .ocean: 38
        case .gas: 30
        case .ice: 70
        case .lava: 55
        case .crystal: 65
        }
    }

    var seed: UInt64 {
        UInt64(PlanetKind.allCases.firstIndex(of: self) ?? 0) * 7919 + 17
    }

    var iconValue: String { "planet:" + rawValue }

    static func of(_ folder: Folder) -> PlanetKind {
        if let spec = PlanetSpec(encoded: folder.icon), let kind = PlanetKind(rawValue: spec.surface) {
            return kind
        }
        // Ordner ohne Planet (z. B. aus dem Sync-Test): fest aus der ID ableiten.
        return allCases[Int(folder.id.uuid.0) % allCases.count]
    }
}

/// Ein Planet, wie er auf dem Bildschirm erscheint: eine Oberfläche, optional mit
/// eigener Farbe und eigener Entscheidung für den Ring.
struct PlanetLook: Hashable, Identifiable, Sendable {
    var kind: PlanetKind
    var color: UInt32?
    var ring: Bool?

    init(kind: PlanetKind, color: UInt32? = nil, ring: Bool? = nil) {
        self.kind = kind
        self.color = color
        self.ring = ring
    }

    var id: String { iconValue }
    var isCustom: Bool { color != nil || ring != nil }
    var hasRing: Bool { ring ?? (kind == .ring) }
    var name: String { isCustom ? "Eigener Planet" : kind.name }

    var iconValue: String {
        PlanetSpec(surface: kind.rawValue, color: color, ring: ring).encoded
    }

    var glow: Color {
        color.map { Color(hex: $0) } ?? kind.glow
    }

    /// Hell, Mitte, dunkel. Bei eigener Farbe aus ihr abgeleitet.
    var palette: (Color, Color, Color) {
        guard let color else { return kind.palette }
        return (Color(hex: Self.mix(color, with: 0xFFFFFF, 0.65)), Color(hex: color), Color(hex: Self.mix(color, with: 0x000000, 0.62)))
    }

    private static func mix(_ a: UInt32, with b: UInt32, _ amount: Double) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let from = Double((a >> shift) & 0xFF), to = Double((b >> shift) & 0xFF)
            return UInt32((from + (to - from) * amount).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }

    static func of(_ folder: Folder) -> PlanetLook {
        guard let spec = PlanetSpec(encoded: folder.icon), let kind = PlanetKind(rawValue: spec.surface) else {
            return PlanetLook(kind: PlanetKind.of(folder))
        }
        return PlanetLook(kind: kind, color: spec.color, ring: spec.ring)
    }
}

/// Einfacher, reproduzierbarer Zufall – damit jeder Planet immer gleich aussieht.
struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double((state >> 33) & 0xFFFFFF) / Double(0xFFFFFF)
    }
}

/// Ein Planet. Füllt den Rahmen, den der Aufrufer vorgibt (quadratisch).
struct PlanetView: View {
    let look: PlanetLook
    var animated = true

    init(kind: PlanetKind, animated: Bool = true) {
        look = PlanetLook(kind: kind)
        self.animated = animated
    }

    init(look: PlanetLook, animated: Bool = true) {
        self.look = look
        self.animated = animated
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !animated)) { timeline in
            let time = animated ? timeline.date.timeIntervalSinceReferenceDate : 0
            Canvas { context, size in
                PlanetPainter.draw(look, in: context, size: size, time: time)
            }
        }
        .accessibilityLabel(look.name)
    }
}

/// Planet mit kreisenden Monden (Unterordner).
struct PlanetWithMoons: View {
    let kind: PlanetLook
    let moons: [PlanetLook]
    var planetSize: CGFloat = 92

    @State private var spinning = false

    var body: some View {
        ZStack {
            ForEach(Array(moons.prefix(3).enumerated()), id: \.offset) { index, moon in
                let radius = planetSize * 0.56 + CGFloat(index) * 12
                ZStack {
                    Circle()
                        .stroke(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                        .frame(width: radius * 2, height: radius * 2)
                    PlanetView(look: moon, animated: false)
                        .frame(width: 16, height: 16)
                        .offset(y: -radius)
                }
                .rotationEffect(.degrees((spinning ? 360 : 0) + Double(index) * 140))
                .animation(.linear(duration: 14 + Double(index) * 7).repeatForever(autoreverses: false), value: spinning)
            }
            PlanetView(look: kind)
                .frame(width: planetSize, height: planetSize)
        }
        .onAppear { spinning = true }
    }
}

/// Zeichnet einen Planeten in einem 100×100-Raster.
enum PlanetPainter {
    static func draw(_ look: PlanetLook, in context: GraphicsContext, size: CGSize, time: Double) {
        let kind = look.kind
        var ctx = context
        let scale = min(size.width, size.height) / 100
        ctx.translateBy(x: (size.width - 100 * scale) / 2, y: (size.height - 100 * scale) / 2)
        ctx.scaleBy(x: scale, y: scale)

        let (light, mid, dark) = look.palette
        let center = CGPoint(x: 50, y: 50)
        let sphere = Path(ellipseIn: CGRect(x: 17, y: 17, width: 66, height: 66))

        // Leuchten (Atmosphäre)
        ctx.fill(
            Path(ellipseIn: CGRect(x: 6, y: 6, width: 88, height: 88)),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: look.glow.opacity(0.55), location: 0.6),
                    .init(color: look.glow.opacity(0), location: 1),
                ]),
                center: center, startRadius: 0, endRadius: 44))

        if look.hasRing { drawRing(in: ctx, front: false) }

        // Kugel
        ctx.fill(sphere, with: .radialGradient(
            Gradient(stops: [
                .init(color: light, location: 0),
                .init(color: mid, location: 0.55),
                .init(color: dark, location: 1),
            ]),
            center: CGPoint(x: 40.8, y: 38.1), startRadius: 0, endRadius: 47.5))

        // Oberfläche: driftet nach links und wiederholt sich → wirkt wie Drehung
        var surface = ctx
        surface.clip(to: sphere)
        let offset = (time / kind.rotationPeriod).truncatingRemainder(dividingBy: 1) * 100
        surface.translateBy(x: -offset, y: 0)
        drawFeatures(kind, in: surface, time: time)
        surface.translateBy(x: 100, y: 0)
        drawFeatures(kind, in: surface, time: time)

        // Eigene Farbe: Die Oberfläche behält ihre Struktur und nimmt den Farbton an.
        if look.color != nil {
            var tint = ctx
            tint.clip(to: sphere)
            tint.blendMode = .color
            tint.fill(sphere, with: .color(mid))
        }

        // Schattenseite
        ctx.fill(sphere, with: .radialGradient(
            Gradient(stops: [
                .init(color: .black.opacity(0), location: 0.5),
                .init(color: .black.opacity(0.55), location: 1),
            ]),
            center: CGPoint(x: 39.4, y: 36.8), startRadius: 0, endRadius: 52.8))

        // Glanzlicht und Lichtkante
        var gloss = ctx
        gloss.translateBy(x: 40, y: 36)
        gloss.rotate(by: .degrees(-30))
        gloss.fill(Path(ellipseIn: CGRect(x: -12, y: -7, width: 24, height: 14)), with: .color(.white.opacity(0.18)))
        ctx.stroke(Path(ellipseIn: CGRect(x: 17.5, y: 17.5, width: 65, height: 65)), with: .color(.white.opacity(0.35)), lineWidth: 0.8)

        if look.hasRing { drawRing(in: ctx, front: true) }
    }

    private static func drawRing(in context: GraphicsContext, front: Bool) {
        var ring = context
        ring.translateBy(x: 50, y: 50)
        ring.rotate(by: .degrees(-18))
        let shading = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [Color(hex: 0xE9D2A0), Color(hex: 0xFFF3D6), Color(hex: 0xB98E55)]),
            startPoint: CGPoint(x: -49, y: 0), endPoint: CGPoint(x: 49, y: 0))
        if front {
            // Nur die vordere (untere) Hälfte – sie liegt vor der Kugel.
            var arc = Path()
            for step in 0...40 {
                let angle = Double(step) / 40 * .pi
                let point = CGPoint(x: 49 * cos(angle), y: 12 * sin(angle))
                if step == 0 { arc.move(to: point) } else { arc.addLine(to: point) }
            }
            ring.stroke(arc, with: shading, lineWidth: 6)
        } else {
            ring.opacity = 0.9
            ring.stroke(Path(ellipseIn: CGRect(x: -49, y: -12, width: 98, height: 24)), with: shading, lineWidth: 6)
        }
    }

    private static func circle(_ x: Double, _ y: Double, _ r: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }

    private static func drawFeatures(_ kind: PlanetKind, in ctx: GraphicsContext, time: Double) {
        var rnd = SeededRandom(seed: kind.seed)
        switch kind {
        case .ring, .gas:
            let bands: [UInt32] = kind == .ring
                ? [0xF3D49A, 0xD19D5C, 0xFBE6BD, 0xC48F52]
                : [0xF5C399, 0xC98057, 0xFFE6CC, 0xA9603F, 0xEDB186]
            var y = 14.0
            var index = 0
            while y < 88 {
                let height = 5 + rnd.next() * 9
                let wave1 = rnd.next() * 4 - 2
                let wave2 = rnd.next() * 4 - 2
                var band = Path()
                band.move(to: CGPoint(x: 0, y: y))
                band.addQuadCurve(to: CGPoint(x: 50, y: y), control: CGPoint(x: 25, y: y + wave1))
                band.addQuadCurve(to: CGPoint(x: 100, y: y), control: CGPoint(x: 75, y: y - wave1))
                band.addLine(to: CGPoint(x: 100, y: y + height))
                band.addQuadCurve(to: CGPoint(x: 50, y: y + height), control: CGPoint(x: 75, y: y + height + wave2))
                band.addQuadCurve(to: CGPoint(x: 0, y: y + height), control: CGPoint(x: 25, y: y + height - wave2))
                band.closeSubpath()
                ctx.fill(band, with: .color(Color(hex: bands[index % bands.count], opacity: 0.85)))
                y += height
                index += 1
            }
            if kind == .gas {
                // Sturm
                ctx.fill(Path(ellipseIn: CGRect(x: 55, y: 55, width: 18, height: 10)), with: .color(Color(hex: 0xB4452E, opacity: 0.85)))
                ctx.fill(Path(ellipseIn: CGRect(x: 59, y: 57.4, width: 10, height: 5.2)), with: .color(Color(hex: 0xE07A55)))
            }

        case .mars:
            for _ in 0..<9 {
                let x = rnd.next() * 100, y = 22 + rnd.next() * 56, r = 2 + rnd.next() * 5
                ctx.fill(circle(x, y, r), with: .color(Color(hex: 0x8E2F1C, opacity: 0.45)))
                ctx.fill(circle(x - r * 0.25, y - r * 0.25, r * 0.7), with: .color(Color(hex: 0xF08A62, opacity: 0.35)))
            }

        case .ocean:
            var land = Path()
            land.move(to: CGPoint(x: 8, y: 46))
            land.addCurve(to: CGPoint(x: 32, y: 48), control1: CGPoint(x: 16, y: 38), control2: CGPoint(x: 28, y: 40))
            land.addCurve(to: CGPoint(x: 36, y: 68), control1: CGPoint(x: 36, y: 56), control2: CGPoint(x: 26, y: 64))
            land.addCurve(to: CGPoint(x: 48, y: 56), control1: CGPoint(x: 46, y: 72), control2: CGPoint(x: 50, y: 64))
            land.closeSubpath()
            var island = Path()
            island.move(to: CGPoint(x: 60, y: 30))
            island.addCurve(to: CGPoint(x: 80, y: 40), control1: CGPoint(x: 70, y: 26), control2: CGPoint(x: 82, y: 32))
            island.addCurve(to: CGPoint(x: 64, y: 50), control1: CGPoint(x: 78, y: 48), control2: CGPoint(x: 68, y: 44))
            island.closeSubpath()
            ctx.fill(land, with: .color(Color(hex: 0x3FBF9A, opacity: 0.8)))
            ctx.fill(island, with: .color(Color(hex: 0x3FBF9A, opacity: 0.75)))
            for _ in 0..<6 {
                let x = rnd.next() * 100, y = 20 + rnd.next() * 60
                let rx = 8 + rnd.next() * 14, ry = 1.5 + rnd.next() * 2
                ctx.fill(Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry)), with: .color(.white.opacity(0.55)))
            }

        case .ice:
            for _ in 0..<7 {
                let x = rnd.next() * 100, y = 20 + rnd.next() * 60
                let bend = CGPoint(x: x + 6 + rnd.next() * 8, y: y + rnd.next() * 8 - 4)
                let end = CGPoint(x: bend.x + 4 + rnd.next() * 6, y: bend.y + rnd.next() * 10 - 5)
                var crack = Path()
                crack.move(to: CGPoint(x: x, y: y))
                crack.addLine(to: bend)
                crack.addLine(to: end)
                ctx.stroke(crack, with: .color(Color(hex: 0x7FB5D6, opacity: 0.8)), lineWidth: 1.2)
            }

        case .lava:
            var glowing = ctx
            glowing.opacity = 0.78 + 0.22 * sin(time * 2) // Lava "atmet"
            for _ in 0..<8 {
                let x = rnd.next() * 100, y = 18 + rnd.next() * 64
                let control = CGPoint(x: x + 5 + rnd.next() * 5, y: y + rnd.next() * 8 - 4)
                let mid = CGPoint(x: x + 10 + rnd.next() * 8, y: y + rnd.next() * 6 - 3)
                let end = CGPoint(x: mid.x + 8 + rnd.next() * 6, y: mid.y + rnd.next() * 6 - 3)
                let width = 1.2 + rnd.next() * 1.6
                var vein = Path()
                vein.move(to: CGPoint(x: x, y: y))
                vein.addQuadCurve(to: mid, control: control)
                vein.addQuadCurve(to: end, control: CGPoint(x: (mid.x + end.x) / 2, y: mid.y + (mid.y - control.y)))
                glowing.stroke(vein, with: .color(Color(hex: 0xFF8A3A)), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }

        case .crystal:
            for _ in 0..<7 {
                let x = rnd.next() * 100, y = 16 + rnd.next() * 66, alpha = 0.1 + rnd.next() * 0.25
                var facet = Path()
                facet.move(to: CGPoint(x: x, y: y))
                facet.addLine(to: CGPoint(x: x + 7, y: y - 9))
                facet.addLine(to: CGPoint(x: x + 14, y: y))
                facet.addLine(to: CGPoint(x: x + 7, y: y + 9))
                facet.closeSubpath()
                ctx.fill(facet, with: .color(.white.opacity(alpha)))
            }
        }
    }
}
