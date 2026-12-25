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

enum CoverStyle: String, CaseIterable, Identifiable, Sendable {
    case nebula, ink, sky, sand, sage, coral, mars

    var id: String { rawValue }

    var isLight: Bool { self == .sky || self == .sand }

    enum Art { case stars, patch, lines, none }

    var art: Art {
        switch self {
        case .nebula: .stars
        case .ink, .sage, .mars: .patch
        case .sand, .sky: .lines
        case .coral: .none
        }
    }

    var background: AnyShapeStyle {
        switch self {
        case .nebula:
            AnyShapeStyle(RadialGradient(
                colors: [Color(hex: 0x8B7CFF), Color(hex: 0x4B3FD1), Color(hex: 0x1B1650)],
                center: UnitPoint(x: 0.8, y: 0.1), startRadius: 0, endRadius: 220))
        case .ink:
            AnyShapeStyle(Color(hex: 0x1F2433))
        case .sky:
            AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xCFE3FF), Color(hex: 0x8FB6F2)], startPoint: .top, endPoint: .bottom))
        case .sand:
            AnyShapeStyle(Color(hex: 0xE9DCC6))
        case .sage:
            AnyShapeStyle(Color(hex: 0x9DB5A0))
        case .coral:
            AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xFF9A7A), Color(hex: 0xF0655A)], startPoint: .topLeading, endPoint: .bottomTrailing))
        case .mars:
            AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xE9794C), Color(hex: 0xA83A26)], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }

    static func of(_ notebook: Notebook) -> CoverStyle {
        CoverStyle(rawValue: notebook.coverStyle) ?? allCases[Int(notebook.id.uuid.1) % allCases.count]
    }
}

struct NotebookCoverView: View {
    let style: CoverStyle
    var title: String = ""

    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 5, bottomLeadingRadius: 5,
            bottomTrailingRadius: 13, topTrailingRadius: 13,
            style: .continuous)
        ZStack(alignment: .bottomLeading) {
            shape.fill(style.background)
            CoverArt(style: style)
            // Buchrücken
            LinearGradient(
                colors: [.black.opacity(0.22), .black.opacity(0.04), .white.opacity(0.18)],
                startPoint: .leading, endPoint: .trailing)
                .frame(width: 11)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            // Glanz
            LinearGradient(
                stops: [.init(color: .white.opacity(0.28), location: 0), .init(color: .white.opacity(0), location: 0.4)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            if !title.isEmpty {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(style.isLight ? Color.black.opacity(0.75) : Color.white.opacity(0.92))
                    .lineLimit(2)
                    .padding(.leading, 20)
                    .padding([.trailing, .bottom], 12)
            }
        }
        .aspectRatio(3.0 / 4.0, contentMode: .fit)
        .clipShape(shape)
        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
        .shadow(color: Color(hex: 0x14183C, opacity: 0.16), radius: 14, y: 10)
    }
}

private struct CoverArt: View {
    let style: CoverStyle

    var body: some View {
        let ink = style.isLight ? Color(hex: 0x2A2E45) : Color.white
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            switch style.art {
            case .stars:
                Canvas { ctx, size in
                    let stars: [(Double, Double, Double)] = [(0.3, 0.3, 1.2), (0.6, 0.2, 1.0), (0.75, 0.55, 1.4), (0.45, 0.7, 1.0), (0.85, 0.8, 1.0), (0.2, 0.6, 0.8)]
                    for (x, y, r) in stars {
                        let rect = CGRect(x: x * size.width - r, y: y * size.height - r, width: 2 * r, height: 2 * r)
                        ctx.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.9)))
                    }
                }
            case .patch:
                // Missions-Abzeichen: Kreis mit Umlaufbahn
                ZStack {
                    Circle().stroke(ink, lineWidth: 2)
                    Circle().fill(ink).padding(w * 0.11)
                    Ellipse()
                        .stroke(ink, lineWidth: 2)
                        .frame(width: w * 0.52, height: w * 0.08)
                        .rotationEffect(.degrees(-18))
                }
                .frame(width: w * 0.38, height: w * 0.38)
                .opacity(0.8)
                .position(x: w * 0.55, y: h * 0.38)
            case .lines:
                VStack(alignment: .leading, spacing: h * 0.045) {
                    ForEach(0..<5, id: \.self) { _ in
                        Rectangle().fill(ink.opacity(0.22)).frame(height: 1.5)
                    }
                }
                .padding(.leading, w * 0.2)
                .padding(.trailing, w * 0.12)
                .padding(.top, h * 0.12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            case .none:
                EmptyView()
            }
        }
    }
}

// MARK: - Papier

enum PaperTemplate: String, CaseIterable, Identifiable, Sendable {
    case blank, lined, grid, stars

    var id: String { rawValue }

    var name: String {
        switch self {
        case .blank: "Blanko"
        case .lined: "Liniert"
        case .grid: "Kariert"
        case .stars: "Sternenraster"
        }
    }

    static func of(_ notebook: Notebook) -> PaperTemplate {
        PaperTemplate(rawValue: notebook.paperTemplate) ?? .blank
    }
}

struct PaperView: View {
    let template: PaperTemplate
    var spacing: CGFloat = 10

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Esro.paper))
            switch template {
            case .blank:
                break
            case .lined:
                var path = Path()
                var y = spacing * 1.5
                while y < size.height {
                    path.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.7))
                    y += spacing
                }
                ctx.fill(path, with: .color(Esro.indigo.opacity(0.28)))
            case .grid:
                var path = Path()
                var x = spacing
                while x < size.width {
                    path.addRect(CGRect(x: x, y: 0, width: 0.5, height: size.height))
                    x += spacing
                }
                var y = spacing
                while y < size.height {
                    path.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5))
                    y += spacing
                }
                ctx.fill(path, with: .color(.black.opacity(0.12)))
            case .stars:
                var path = Path()
                var y = spacing / 2
                while y < size.height {
                    var x = spacing / 2
                    while x < size.width {
                        path.addEllipse(in: CGRect(x: x - 0.7, y: y - 0.7, width: 1.4, height: 1.4))
                        x += spacing
                    }
                    y += spacing
                }
                ctx.fill(path, with: .color(.black.opacity(0.3)))
            }
        }
    }
}
