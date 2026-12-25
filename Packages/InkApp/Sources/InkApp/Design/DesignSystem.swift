import Combine
import InkCore
import SwiftUI

// Gestaltung von EsroNote: Farben, Glas, Cover, Papier.
// Prototyp: design/prototype.html

extension Color {
    /// Farbe aus Hex-Wert, z. B. `Color(hex: 0x5E5CE6)`.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

enum Esro {
    /// Orbit-Indigo – Akzent, Auswahl.
    static let indigo = Color(hex: 0x5E5CE6)
    /// Visier-Gold – nur für kleine Akzente.
    static let visor = Color(hex: 0xF6A93B)
    /// Tiefraum – Dunkelmodus.
    static let space = Color(hex: 0x0B0F24)
    static let paper = Color(hex: 0xFCFBF8)
}

// MARK: - Glas

extension View {
    /// Liquid Glass ab iOS 26, davor Milchglas (Material) als Ersatz.
    @ViewBuilder
    func esroGlass<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.35), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
        }
    }

    /// Quelle für den Zoom-Übergang (iOS 18+), sonst ohne Wirkung.
    @ViewBuilder
    func zoomSource(id: some Hashable, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18, *) {
            self.matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    /// Ziel des Zoom-Übergangs: das Notizbuch "wächst" aus seinem Cover.
    @ViewBuilder
    func zoomDestination(id: some Hashable, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18, *) {
            self.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}

/// Knopf, der beim Drücken federnd kleiner wird.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.35, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .tracking(0.4)
    }
}

// MARK: - Notizbuch-Cover

/// Cover im Stil echter Hefte: flach von vorn, kaum gerundet.
/// Eigene Entwürfe in vier Serien. Die Rohwerte der ersten Cover
/// ("nebula", "ink", "sky" …) bleiben gleich, damit alte Notizbücher passen.
enum CoverStyle: String, CaseIterable, Identifiable, Sendable {
    // Studio: Stoffrücken, Etikett, Schriftzug
    case sky, sand, coral, sage, lilac, gray, petrol, terracotta
    // Pastell: kleine Illustration
    case pink, mint, peach, sun, cloud
    // Klassik: Materialien
    case kraft, ink, mars, black, forest, cognac
    // Kosmos
    case nebula, midnight, aurora, eclipse, dusk

    var id: String { rawValue }

    enum Series: String, CaseIterable, Identifiable {
        case studio, pastel, classic, cosmic

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .studio: "Studio"
            case .pastel: "Pastell"
            case .classic: "Klassik"
            case .cosmic: "Kosmos"
            }
        }
    }

    var series: Series {
        switch self {
        case .sky, .sand, .coral, .sage, .lilac, .gray, .petrol, .terracotta: .studio
        case .pink, .mint, .peach, .sun, .cloud: .pastel
        case .kraft, .ink, .mars, .black, .forest, .cognac: .classic
        case .nebula, .midnight, .aurora, .eclipse, .dusk: .cosmic
        }
    }

    var displayName: String {
        switch self {
        case .sky: "Blau"
        case .sand: "Sand"
        case .coral: "Rosé"
        case .sage: "Salbei"
        case .lilac: "Flieder"
        case .gray: "Grau"
        case .pink: "Ringplanet"
        case .mint: "Astronaut"
        case .peach: "Mond"
        case .kraft: "Kraftpapier"
        case .ink: "Leder Marine"
        case .mars: "Leder Bordeaux"
        case .black: "Schwarz & Gold"
        case .nebula: "Nebel"
        case .midnight: "Sternbild"
        case .petrol: "Petrol"
        case .terracotta: "Terrakotta"
        case .sun: "Sonne"
        case .cloud: "Wolke"
        case .forest: "Leder Tanne"
        case .cognac: "Leder Cognac"
        case .aurora: "Polarlicht"
        case .eclipse: "Finsternis"
        case .dusk: "Abendrot"
        }
    }

    /// Grundfarbe des Covers.
    var base: UInt32 {
        switch self {
        case .sky: 0xCBD6E6
        case .sand: 0xE7DAC2
        case .coral: 0xEDCFCB
        case .sage: 0xCDD8C6
        case .lilac: 0xDCD3EA
        case .gray: 0xD9D9DD
        case .pink: 0xF4C9CF
        case .mint: 0xCFE9DD
        case .peach: 0xF7D7BE
        case .kraft: 0xC9A679
        case .ink: 0x26314F
        case .mars: 0x6B2833
        case .black: 0x1C1D22
        case .nebula: 0x2A2170
        case .midnight: 0x141A33
        case .petrol: 0xBFDDE0
        case .terracotta: 0xEBD3C0
        case .sun: 0xF9E7A8
        case .cloud: 0xD6E6F7
        case .forest: 0x24422F
        case .cognac: 0x7A4A25
        case .aurora: 0x0E2A3A
        case .eclipse: 0x0B0B12
        case .dusk: 0x3A1F52
        }
    }

    /// Farbe des Stoffrückens (Studio) bzw. der Akzente.
    var accent: UInt32 {
        switch self {
        case .sky: 0x3F6FB6
        case .sand: 0x2F3E77
        case .coral: 0xD0646A
        case .sage: 0x4F8262
        case .lilac: 0x7159B5
        case .gray: 0xE0879A
        case .pink: 0xD9707F
        case .mint: 0x3E8E6D
        case .peach: 0xD98452
        case .kraft: 0x5A3E22
        case .ink, .mars, .black, .forest, .cognac: 0xCDB27A // Gold
        case .petrol: 0x1F7A8C
        case .terracotta: 0xB5562A
        case .sun: 0xC98A1B
        case .cloud: 0x4C7FB8
        case .aurora: 0x7CF0C8
        case .eclipse: 0xF2B866
        case .dusk: 0xF7A8C4
        case .nebula: 0xB8A8FF
        case .midnight: 0xE9E4C8
        }
    }

    var isDark: Bool {
        switch self {
        case .ink, .mars, .black, .forest, .cognac, .nebula, .midnight, .aurora, .eclipse, .dusk: true
        default: false
        }
    }

    /// Notizbücher ohne gültiges Cover bekommen daraus ein festes. Die Liste bleibt
    /// gleich, auch wenn neue Cover dazukommen: Sonst würden alte ihr Aussehen ändern.
    private static let fallbacks: [CoverStyle] = [
        .sky, .sand, .coral, .sage, .lilac, .gray, .pink, .mint, .peach,
        .kraft, .ink, .mars, .black, .nebula, .midnight,
    ]

    static func of(_ notebook: Notebook) -> CoverStyle {
        CoverStyle(rawValue: notebook.coverStyle) ?? fallbacks[Int(notebook.id.uuid.1) % fallbacks.count]
    }
}

/// Ein Notizbuch-Cover. `depth` zeigt es leicht gedreht mit Seitenkanten
/// (für die Auswahl), sonst flach von vorn.
struct NotebookCoverView: View {
    let style: CoverStyle
    var title: String = ""
    var depth = false
    /// Eigenes Foto statt des Entwurfs.
    var photoID: UUID?

    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 2, bottomLeadingRadius: 2,
            bottomTrailingRadius: 4, topTrailingRadius: 4,
            style: .continuous)
        ZStack {
            if depth {
                // Seitenkanten: dünner Papierblock, rechts und unten knapp sichtbar.
                ForEach([3, 2, 1], id: \.self) { i in
                    shape
                        .fill(Color(white: 0.99 - Double(i) * 0.03))
                        .offset(x: CGFloat(i) * 0.9, y: CGFloat(i) * 0.6)
                }
            }
            CoverSurface(style: style, title: title, photoID: photoID)
                .clipShape(shape)
                .overlay(shape.stroke(Color.black.opacity(0.08), lineWidth: 0.5))
                .overlay {
                    if depth {
                        // Die Tiefe kommt vom Licht: Rundung am Rücken, matter Glanz oben.
                        GeometryReader { geo in
                            HStack(spacing: 0) {
                                LinearGradient(
                                    colors: [.black.opacity(0.22), .white.opacity(0.1), .clear],
                                    startPoint: .leading, endPoint: .trailing)
                                    .frame(width: geo.size.width * 0.07)
                                Spacer(minLength: 0)
                            }
                            LinearGradient(
                                colors: [.white.opacity(0.1), .clear, .black.opacity(0.06)],
                                startPoint: .topLeading, endPoint: .bottomTrailing)
                        }
                        .clipShape(shape)
                        .allowsHitTesting(false)
                    }
                }
        }
        .aspectRatio(3.0 / 4.0, contentMode: .fit)
        .shadow(color: .black.opacity(depth ? 0.2 : 0.12), radius: depth ? 9 : 4, x: depth ? 3 : 0, y: depth ? 6 : 2)
        // Nur ein Hauch: Zu viel Drehung lässt ein Heft verzerrt statt räumlich wirken.
        .rotation3DEffect(.degrees(depth ? 3.5 : 0), axis: (x: 0, y: 1, z: 0), anchor: .center, perspective: 0.3)
    }
}

/// Die Vorderseite eines Covers – skaliert sich mit der Größe
/// (Miniatur in der Bibliothek wie auch ganzes Deckblatt).
struct CoverSurface: View {
    let style: CoverStyle
    var title: String = ""
    var photoID: UUID?

    /// Wird hochgezählt, wenn ein Bild aus der Cloud ankommt.
    @State private var imageTick = 0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let base = Color(hex: style.base)
            let accent = Color(hex: style.accent)
            if let photoID {
                photoCover(photoID, w: w, h: h)
            } else {
            ZStack(alignment: .topLeading) {
                base
                // leichtes Licht von oben
                LinearGradient(colors: [.white.opacity(0.12), .clear, .black.opacity(0.08)], startPoint: .top, endPoint: .bottom)
                CoverTexture(style: style)
                decoration(w: w, h: h, accent: accent)
                titleView(w: w, h: h, accent: accent)
            }
            }
        }
    }

    /// Eigenes Foto: füllt das Cover, der Titel steht gut lesbar darauf.
    private func photoCover(_ id: UUID, w: CGFloat, h: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            Color(hex: style.base)
            if let image = PageImages.shared.image(id) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: w, height: h)
                    .clipped()
            }
            if !title.isEmpty {
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                Text(title)
                    .font(.system(size: w * 0.075, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .padding(w * 0.06)
            }
        }
        .frame(width: w, height: h)
        .id(imageTick)
        .onReceive(NotificationCenter.default.publisher(for: .pageImageArrived)) { _ in
            imageTick += 1
        }
    }

    @ViewBuilder
    private func decoration(w: CGFloat, h: CGFloat, accent: Color) -> some View {
        switch style.series {
        case .studio:
            // Stoffrücken links
            ZStack(alignment: .trailing) {
                LinearGradient(colors: [accent.opacity(0.85), accent, accent.opacity(0.9)], startPoint: .leading, endPoint: .trailing)
                Rectangle().fill(Color.white.opacity(0.35)).frame(width: max(0.5, w * 0.004))
            }
            .frame(width: w * 0.085, height: h)
            // Schriftzug unten rechts
            Text("EsroNote")
                .font(.system(size: w * 0.1, weight: .semibold, design: .serif).italic())
                .foregroundStyle(accent)
                .position(x: w * 0.66, y: h * 0.86)

        case .pastel:
            switch style {
            case .pink:
                PlanetView(kind: .ring, animated: false)
                    .frame(width: w * 0.5, height: w * 0.5)
                    .position(x: w * 0.66, y: h * 0.7)
            case .mint:
                AstronautView()
                    .frame(width: w * 0.62, height: w * 0.62)
                    .position(x: w * 0.6, y: h * 0.7)
            default:
                MoonShape()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: w * 0.34, height: w * 0.34)
                    .position(x: w * 0.68, y: h * 0.68)
            }
            StarDots(count: 9, seed: UInt64(style.base), color: .white.opacity(0.8))

        case .classic:
            if style == .kraft {
                EmptyView()
            } else {
                // Goldene Ziernaht / Rahmen
                RoundedRectangle(cornerRadius: w * 0.02)
                    .stroke(accent.opacity(0.75), style: StrokeStyle(lineWidth: max(0.5, w * 0.006), dash: style == .black ? [] : [w * 0.022, w * 0.016]))
                    .padding(w * 0.05)
            }

        case .cosmic:
            if style == .nebula {
                RadialGradient(colors: [Color(hex: 0x9C86FF).opacity(0.7), .clear], center: UnitPoint(x: 0.8, y: 0.15), startRadius: 0, endRadius: w * 0.9)
                PlanetView(kind: .crystal, animated: false)
                    .frame(width: w * 0.34, height: w * 0.34)
                    .position(x: w * 0.74, y: h * 0.26)
            } else if style == .aurora {
                LinearGradient(
                    colors: [accent.opacity(0.55), Color(hex: 0x4A7CFF).opacity(0.25), .clear],
                    startPoint: .topLeading, endPoint: .center)
            } else if style == .eclipse {
                Circle()
                    .fill(Color.black)
                    .frame(width: w * 0.42, height: w * 0.42)
                    .shadow(color: accent, radius: w * 0.05)
                    .position(x: w * 0.62, y: h * 0.3)
            } else if style == .dusk {
                LinearGradient(colors: [.clear, accent.opacity(0.5)], startPoint: .center, endPoint: .bottom)
            } else {
                Constellation(color: accent.opacity(0.75))
            }
            StarDots(count: 22, seed: UInt64(style.base), color: .white.opacity(0.85))
        }
    }

    @ViewBuilder
    private func titleView(w: CGFloat, h: CGFloat, accent: Color) -> some View {
        if !title.isEmpty {
            switch style.series {
            case .studio:
                // Etikett
                Text(title)
                    .font(.system(size: w * 0.072, weight: .medium))
                    .foregroundStyle(Color(hex: 0x2B2D35))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, w * 0.04)
                    .frame(width: w * 0.64, height: h * 0.14, alignment: .leading)
                    .background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: w * 0.012))
                    .position(x: w * 0.56, y: h * 0.2)
            case .pastel:
                Text(title)
                    .font(.system(size: w * 0.07, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, w * 0.045)
                    .padding(.vertical, w * 0.025)
                    .background(Color.white.opacity(0.75), in: Capsule())
                    .position(x: w * 0.42, y: h * 0.18)
            case .classic:
                if style == .kraft {
                    VStack(spacing: h * 0.012) {
                        Text(title)
                            .font(.system(size: w * 0.07, weight: .semibold, design: .serif))
                            .foregroundStyle(Color(hex: 0x3B2A17))
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                        Rectangle().fill(Color(hex: 0x3B2A17).opacity(0.3)).frame(height: max(0.5, w * 0.003))
                        Rectangle().fill(Color(hex: 0x3B2A17).opacity(0.3)).frame(height: max(0.5, w * 0.003))
                    }
                    .padding(w * 0.05)
                    .frame(width: w * 0.66)
                    .background(Color(hex: 0xF5EEDD), in: RoundedRectangle(cornerRadius: w * 0.015))
                    .position(x: w * 0.5, y: h * 0.3)
                } else {
                    VStack(spacing: h * 0.015) {
                        Text(title)
                            .font(.system(size: w * 0.08, weight: .semibold, design: .serif))
                            .foregroundStyle(accent)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                        Rectangle().fill(accent.opacity(0.6)).frame(width: w * 0.22, height: max(0.5, w * 0.004))
                    }
                    .frame(width: w * 0.8)
                    .position(x: w * 0.5, y: h * 0.4)
                }
            case .cosmic:
                Text(title)
                    .font(.system(size: w * 0.075, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .frame(width: w * 0.8, alignment: .leading)
                    .position(x: w * 0.48, y: h * 0.84)
            }
        }
    }
}

/// Feine Oberfläche: Leinen, Kraftpapier, Leder.
private struct CoverTexture: View {
    let style: CoverStyle

    var body: some View {
        Canvas { ctx, size in
            var rnd = SeededRandom(seed: UInt64(style.base) &+ 7)
            switch style.series {
            case .studio:
                var lines = Path()
                var x = -size.height
                while x < size.width {
                    lines.move(to: CGPoint(x: x, y: size.height))
                    lines.addLine(to: CGPoint(x: x + size.height, y: 0))
                    x += max(2, size.width * 0.012)
                }
                ctx.stroke(lines, with: .color(.black.opacity(0.025)), lineWidth: 0.5)
            case .classic:
                let count = Int(size.width * size.height / 40)
                let dark = style == .kraft ? Color(hex: 0x5A3E22) : Color.black
                for _ in 0..<min(count, 4000) {
                    let p = CGPoint(x: rnd.next() * size.width, y: rnd.next() * size.height)
                    let r = 0.3 + rnd.next() * 0.7
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: r, height: r)),
                             with: .color(dark.opacity(style == .kraft ? 0.18 : 0.12)))
                }
            default:
                break
            }
        }
        .allowsHitTesting(false)
    }
}

/// Kleine Sterne (reproduzierbar verteilt).
private struct StarDots: View {
    let count: Int
    let seed: UInt64
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            var rnd = SeededRandom(seed: seed)
            for _ in 0..<count {
                let r = (0.6 + rnd.next() * 1.2) * size.width / 160
                let p = CGPoint(x: rnd.next() * size.width, y: rnd.next() * size.height)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Ein einfaches Sternbild mit Verbindungslinien.
private struct Constellation: View {
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let points: [(Double, Double)] = [(0.2, 0.25), (0.35, 0.18), (0.52, 0.3), (0.66, 0.22), (0.78, 0.38), (0.6, 0.48), (0.45, 0.42)]
            let pts = points.map { CGPoint(x: $0.0 * size.width, y: $0.1 * size.height) }
            var path = Path()
            path.addLines(pts)
            ctx.stroke(path, with: .color(color.opacity(0.6)), lineWidth: max(0.5, size.width * 0.004))
            for p in pts {
                let r = size.width * 0.012
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Mondsichel.
private struct MoonShape: Shape {
    func path(in rect: CGRect) -> Path {
        var moon = Path(ellipseIn: rect)
        let bite = Path(ellipseIn: rect.offsetBy(dx: rect.width * 0.32, dy: -rect.height * 0.12))
        moon = moon.subtracting(bite)
        return moon
    }
}

// MARK: - Papier

/// Vorschau eines Papiers – gezeichnet wie die echte Seite, nur verkleinert.
struct PaperView: View {
    let spec: PaperSpec

    var body: some View {
        Canvas { context, size in
            let page = spec.pageSize
            let scale = min(size.width / page.width, size.height / page.height)
            context.withCGContext { cg in
                cg.scaleBy(x: scale, y: scale)
                let pageSize = CGSize(width: page.width, height: page.height)
                PaperRenderer.draw(spec, in: cg, size: pageSize, dirty: CGRect(origin: .zero, size: pageSize))
            }
        }
        .aspectRatio(spec.pageSize.width / spec.pageSize.height, contentMode: .fit)
    }
}
