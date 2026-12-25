import SwiftUI
import UIKit

// Kleine Raumfahrt-Hinweise: Astronaut für Leerzustände, Sternenhimmel
// für den Dunkelmodus, Sync-Satellit.

/// Schwebender Astronaut an der Sicherungsleine (200×200-Raster).
struct AstronautView: View {
    var body: some View {
        Canvas { context, size in
            var ctx = context
            let scale = min(size.width, size.height) / 200
            ctx.scaleBy(x: scale, y: scale)

            var tether = Path()
            tether.move(to: CGPoint(x: 30, y: 170))
            tether.addCurve(to: CGPoint(x: 92, y: 112), control1: CGPoint(x: 60, y: 150), control2: CGPoint(x: 70, y: 120))
            ctx.stroke(tether, with: .color(Color(hex: 0xC9CBD8)), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 6]))

            var figure = ctx
            figure.translateBy(x: 90, y: 40)
            figure.rotate(by: .degrees(-12))
            let suit = Color(hex: 0xF4F5FA)
            let seam = Color(hex: 0xD5D8E4)

            func part(_ rect: CGRect, radius: CGFloat, rotation: Double = 0, pivot: CGPoint = .zero) {
                var piece = figure
                if rotation != 0 {
                    piece.translateBy(x: pivot.x, y: pivot.y)
                    piece.rotate(by: .degrees(rotation))
                    piece.translateBy(x: -pivot.x, y: -pivot.y)
                }
                let path = Path(roundedRect: rect, cornerRadius: radius)
                piece.fill(path, with: .color(suit))
                piece.stroke(path, with: .color(seam), lineWidth: 2)
            }

            part(CGRect(x: 10, y: 62, width: 60, height: 58), radius: 22)
            figure.fill(Path(roundedRect: CGRect(x: 26, y: 80, width: 28, height: 18), cornerRadius: 5), with: .color(Color(hex: 0xE3E5EF)))
            figure.fill(Path(ellipseIn: CGRect(x: 30, y: 86, width: 6, height: 6)), with: .color(Esro.indigo))
            figure.fill(Path(ellipseIn: CGRect(x: 42, y: 86, width: 6, height: 6)), with: .color(Esro.visor))
            part(CGRect(x: -6, y: 70, width: 20, height: 40), radius: 10, rotation: 22, pivot: CGPoint(x: 4, y: 90))
            part(CGRect(x: 66, y: 66, width: 20, height: 40), radius: 10, rotation: -30, pivot: CGPoint(x: 76, y: 86))
            part(CGRect(x: 16, y: 112, width: 20, height: 30), radius: 10)
            part(CGRect(x: 44, y: 112, width: 20, height: 30), radius: 10)

            // Helm
            let helmet = Path(ellipseIn: CGRect(x: 6, y: 2, width: 68, height: 68))
            figure.fill(helmet, with: .color(suit))
            figure.stroke(helmet, with: .color(seam), lineWidth: 2)
            figure.fill(
                Path(roundedRect: CGRect(x: 16, y: 20, width: 48, height: 34), cornerRadius: 17),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x2B2A7A), Esro.space]),
                    startPoint: CGPoint(x: 40, y: 20), endPoint: CGPoint(x: 40, y: 54)))
            var shine = Path()
            shine.move(to: CGPoint(x: 24, y: 30))
            shine.addCurve(to: CGPoint(x: 39, y: 23), control1: CGPoint(x: 28, y: 25), control2: CGPoint(x: 33, y: 23))
            figure.stroke(shine, with: .color(.white.opacity(0.55)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            figure.fill(Path(ellipseIn: CGRect(x: 50.6, y: 40.6, width: 2.8, height: 2.8)), with: .color(.white))
            figure.fill(Path(ellipseIn: CGRect(x: 43, y: 45, width: 2, height: 2)), with: .color(.white))
        }
        .accessibilityHidden(true)
    }
}

/// Leerzustand mit schwebendem Astronauten.
struct AstronautEmptyState: View {
    let title: String
    let message: String

    @State private var floating = false

    var body: some View {
        VStack(spacing: 14) {
            AstronautView()
                .frame(width: 170, height: 170)
                .offset(y: floating ? -10 : 4)
                .rotationEffect(.degrees(floating ? 3 : -4))
                .animation(.easeInOut(duration: 3).repeatForever(autoreverses: true), value: floating)
                .onAppear { floating = true }
            Text(title)
                .font(.title2.weight(.bold))
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}

/// Ruhiger, kaum merklich funkelnder Sternenhimmel.
struct StarfieldView: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0x070A18)))
                var rnd = SeededRandom(seed: 42)
                for _ in 0..<140 {
                    let x = rnd.next() * size.width
                    let y = rnd.next() * size.height
                    let r = 0.3 + rnd.next() * 1.2
                    let phase = rnd.next() * 6.28
                    let speed = 0.2 + rnd.next() * 0.6
                    let alpha = max(0.05, 0.35 + 0.45 * sin(time * speed + phase))
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(alpha)))
                }
            }
        }
        .ignoresSafeArea()
    }
}

/// Hintergrund der Bibliothek: hell = Mondstaub-Grau, dunkel = Sternenhimmel.
struct LibraryBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if colorScheme == .dark {
            StarfieldView()
        } else {
            ZStack {
                Color(uiColor: .systemGroupedBackground)
                RadialGradient(colors: [Esro.indigo.opacity(0.13), .clear], center: .topTrailing, startRadius: 20, endRadius: 620)
                RadialGradient(colors: [Esro.visor.opacity(0.09), .clear], center: .bottomLeading, startRadius: 20, endRadius: 520)
                LivingStars(count: 36, seed: 5, color: Esro.indigo.opacity(0.55), comets: false)
            }
            .ignoresSafeArea()
        }
    }
}

/// Kleiner Planet mit Satellit – der Satellit kreist, solange synchronisiert wird.
struct OrbitIcon: View {
    let spinning: Bool
    var warning = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !spinning)) { timeline in
            let angle = spinning ? timeline.date.timeIntervalSinceReferenceDate * 2 : -0.6
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let r = min(size.width, size.height) / 2 - 2
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(Esro.indigo.opacity(0.25)), lineWidth: 1.5)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(Esro.indigo))
                let satellite = CGPoint(x: c.x + r * cos(angle), y: c.y + r * sin(angle))
                ctx.fill(Path(ellipseIn: CGRect(x: satellite.x - 2.5, y: satellite.y - 2.5, width: 5, height: 5)), with: .color(warning ? .orange : Esro.visor))
            }
        }
        .frame(width: 22, height: 22)
    }
}
