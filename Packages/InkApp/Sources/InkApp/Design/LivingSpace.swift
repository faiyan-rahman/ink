import SwiftUI
import UIKit

// Der lebendige Weltraum: Nebel, Sterne, Kometen, Supernova.
// Regeln: In Notizbüchern bewegt sich nichts, „Bewegung reduzieren“ wird beachtet,
// die Bilder sind fertig gerechnet und werden nur verschoben, das schont den Akku.

/// Fertig gerechnete Bilder aus den Ressourcen.
enum SpaceArt {
    static func url(_ name: String, _ ext: String) -> URL? {
        if let url = Bundle.module.url(forResource: name, withExtension: ext) { return url }
        for folder in ["Gems", "Space", "Resources/Gems", "Resources/Space"] {
            if let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: folder) { return url }
        }
        return nil
    }

    @MainActor private static var cache: [String: UIImage] = [:]

    @MainActor static func image(_ name: String, _ ext: String) -> UIImage? {
        if let cached = cache[name] { return cached }
        guard let url = url(name, ext), let image = UIImage(contentsOfFile: url.path) else { return nil }
        cache[name] = image
        return image
    }

    @MainActor static var nebula: UIImage? { image("space-nebula", "jpg") }
    @MainActor static var supernova: UIImage? { image("space-supernova", "jpg") }
    @MainActor static var rocket: UIImage? { image("space-rocket", "png") }
}

/// Vierzackiger Funkelstern.
struct SparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        sparklePath(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2)
    }
}

func sparklePath(center: CGPoint, radius: CGFloat) -> Path {
    let waist = radius * 0.16
    var path = Path()
    path.move(to: CGPoint(x: center.x, y: center.y - radius))
    path.addQuadCurve(to: CGPoint(x: center.x + radius, y: center.y), control: CGPoint(x: center.x + waist, y: center.y - waist))
    path.addQuadCurve(to: CGPoint(x: center.x, y: center.y + radius), control: CGPoint(x: center.x + waist, y: center.y + waist))
    path.addQuadCurve(to: CGPoint(x: center.x - radius, y: center.y), control: CGPoint(x: center.x - waist, y: center.y + waist))
    path.addQuadCurve(to: CGPoint(x: center.x, y: center.y - radius), control: CGPoint(x: center.x - waist, y: center.y - waist))
    path.closeSubpath()
    return path
}

/// Funkelnde, leicht treibende Sterne. Ab und zu zieht ein Komet vorbei.
struct LivingStars: View {
    var count = 70
    var seed: UInt64 = 7
    var color = Color.white
    var comets = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let count = self.count, seed = self.seed, color = self.color, comets = self.comets, still = reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: still)) { timeline in
            let time = still ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
            Canvas { ctx, size in
                let width = Double(size.width), height = Double(size.height)
                var rnd = SeededRandom(seed: seed &* 2_654_435_761 &+ 11)
                for index in 0..<count {
                    let depth = rnd.next()
                    let drift = time * (0.4 + depth * 1.6)
                    let x: Double = (rnd.next() * width + drift).truncatingRemainder(dividingBy: max(width, 1))
                    let y: Double = rnd.next() * height
                    let phase = rnd.next() * 6.28
                    let speed = 0.4 + rnd.next() * 1.1
                    let twinkle = 0.55 + 0.45 * sin(time * speed + phase)
                    let radius = 0.4 + depth * 1.1
                    let alpha = (0.25 + depth * 0.7) * twinkle
                    if index % 9 == 0 {
                        // Ein paar große, funkelnde Sterne
                        ctx.fill(
                            sparklePath(center: CGPoint(x: x, y: y), radius: (radius + 1.6) * (0.7 + 0.5 * twinkle)),
                            with: .color(color.opacity(min(1, alpha + 0.25))))
                    } else {
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                            with: .color(color.opacity(alpha)))
                    }
                }
                guard comets else { return }
                let period = 17.0
                let slot = (time / period).rounded(.down)
                let local = time - slot * period
                if !still, local < 1.25 {
                    var path = SeededRandom(seed: UInt64(slot) &* 7_046_029_254_386_353_087 &+ seed)
                    _ = path.next()
                    let startX: Double = width * (0.1 + 0.7 * path.next())
                    let startY: Double = height * (0.02 + 0.35 * path.next())
                    let angle = 0.35 + 0.4 * path.next()
                    let travel: Double = max(width, height) * 0.55 * (local / 1.25)
                    let head = CGPoint(x: startX + cos(angle) * travel, y: startY + sin(angle) * travel)
                    let tailLength: Double = min(travel, 90)
                    let tail = CGPoint(x: head.x - cos(angle) * tailLength, y: head.y - sin(angle) * tailLength)
                    let fade = sin(.pi * local / 1.25)
                    var line = Path()
                    line.move(to: tail)
                    line.addLine(to: head)
                    ctx.stroke(
                        line,
                        with: .linearGradient(
                            Gradient(colors: [color.opacity(0), color.opacity(0.9 * fade)]),
                            startPoint: tail, endPoint: head),
                        style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: head.x - 1.6, y: head.y - 1.6, width: 3.2, height: 3.2)),
                        with: .color(color.opacity(fade)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private let constellationPoints: [CGPoint] = [
    CGPoint(x: 0.00, y: 0.92), CGPoint(x: 0.04, y: 0.16), CGPoint(x: 0.24, y: 0.00),
    CGPoint(x: 0.52, y: 0.09), CGPoint(x: 0.78, y: 0.00), CGPoint(x: 1.00, y: 0.30),
    CGPoint(x: 0.96, y: 0.90), CGPoint(x: 0.70, y: 1.00), CGPoint(x: 0.36, y: 0.94),
    CGPoint(x: 0.12, y: 1.00), CGPoint(x: 0.00, y: 0.92),
]

/// Zieht beim Erscheinen ein Sternbild um den Titel. Danach kreist ein Funke darum.
struct TitleConstellation: View {
    var color = Color.white

    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let start = self.start, still = reduceMotion, color = self.color
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { timeline in
            let elapsed = still ? 100 : timeline.date.timeIntervalSince(start)
            Canvas { ctx, size in
                let inset: CGFloat = 13
                let inner = CGSize(width: size.width - inset * 2, height: size.height - inset * 2)
                let points = constellationPoints.map { CGPoint(x: inset + $0.x * inner.width, y: inset + $0.y * inner.height) }
                let segments = points.count - 1
                let progress = min(1, elapsed / 2.6) * Double(segments)
                var line = Path()
                line.move(to: points[0])
                for index in 0..<segments where Double(index) < progress {
                    let fraction = min(1, progress - Double(index))
                    let a = points[index], b = points[index + 1]
                    line.addLine(to: CGPoint(x: a.x + (b.x - a.x) * fraction, y: a.y + (b.y - a.y) * fraction))
                }
                ctx.stroke(line, with: .color(color.opacity(0.28)), style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
                for index in 0..<segments where Double(index) <= progress {
                    let twinkle = 0.7 + 0.3 * sin(elapsed * 1.4 + Double(index) * 2.1)
                    let radius: Double = (index % 3 == 0 ? 4.6 : 2.8) * twinkle
                    ctx.fill(sparklePath(center: points[index], radius: radius), with: .color(color.opacity(0.95)))
                }
                // Kreisender Funke mit Schweif
                guard !still, progress >= Double(segments) else { return }
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                for step in 0..<10 {
                    let angle = elapsed * 0.9 - Double(step) * 0.045
                    let spot = CGPoint(x: Double(center.x) + cos(angle) * Double(size.width / 2 - 3), y: Double(center.y) + sin(angle) * Double(size.height / 2 - 3))
                    let radius: Double = 1.8 * (1 - Double(step) / 10)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: Double(spot.x) - radius, y: Double(spot.y) - radius, width: radius * 2, height: radius * 2)),
                        with: .color(Esro.visor.opacity(1 - Double(step) / 10)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Das große Band oben auf einer Seite: Nebel, Sterne, Supernova, Astronaut, Titel.
struct CosmicHeader: View {
    let title: String
    let subtitle: String
    var height: CGFloat = 176

    @State private var drift = false
    @State private var pulse = false
    @State private var floating = false
    @State private var spin = 0.0
    @State private var burst = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Color(hex: 0x07060F)
                if let nebula = SpaceArt.nebula {
                    Image(uiImage: nebula)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width * 1.3, height: height * 1.3)
                        .offset(x: drift ? -geo.size.width * 0.22 : 0, y: drift ? -8 : 8)
                }
                LivingStars(count: geo.size.width > 500 ? 90 : 55, seed: UInt64(title.count) + 3)
                if let nova = SpaceArt.supernova {
                    Image(uiImage: nova)
                        .resizable()
                        .frame(width: height * 1.25, height: height * 1.25)
                        .blendMode(.screen)
                        .scaleEffect(pulse ? 1.06 : 0.88)
                        .opacity(pulse ? 1 : 0.7)
                        .position(x: geo.size.width - height * 0.52, y: height * 0.46)
                        .onTapGesture { burst += 1 }
                }
                if geo.size.width > 520 {
                    AstronautView()
                        .frame(width: height * 0.62, height: height * 0.62)
                        .rotationEffect(.degrees(spin + (floating ? 5 : -6)))
                        .offset(y: floating ? -7 : 7)
                        .position(x: geo.size.width - height * 1.32, y: height * 0.55)
                        .onTapGesture {
                            withAnimation(.spring(response: 1.1, dampingFraction: 0.7)) { spin += 360 }
                        }
                        .accessibilityLabel("Astronaut")
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text(title)
                        .font(.system(size: geo.size.width > 500 ? 36 : 29, weight: .semibold, design: .serif))
                        .foregroundStyle(.white)
                        .shadow(color: Esro.indigo.opacity(0.9), radius: 14)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .overlay { TitleConstellation().padding(-20) }
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                        .padding(.leading, 10)
                }
                .padding(.leading, 24)
                .padding(.trailing, geo.size.width * 0.3)
            }
            .compositingGroup()
            .supernova(trigger: burst)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
        }
        .shadow(color: Esro.indigo.opacity(0.25), radius: 18, y: 8)
        .onAppear {
            guard !reduceMotion else {
                pulse = true
                return
            }
            withAnimation(.easeInOut(duration: 48).repeatForever(autoreverses: true)) { drift = true }
            withAnimation(.easeInOut(duration: 5.5).repeatForever(autoreverses: true)) { pulse = true }
            withAnimation(.easeInOut(duration: 3.6).repeatForever(autoreverses: true)) { floating = true }
        }
    }
}

/// Kaum merkliches Schweben, zum Beispiel für Planeten.
struct GentleFloat: ViewModifier {
    let seed: Int

    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: up ? -2.5 : 2.5)
            .onAppear {
                guard !reduceMotion else { return }
                let magnitude = abs(seed % 10)
                withAnimation(
                    .easeInOut(duration: 3.2 + Double(magnitude) * 0.25)
                        .repeatForever(autoreverses: true)
                        .delay(Double(magnitude) * 0.17)
                ) { up = true }
            }
    }
}

/// Eine kurze Supernova über dem Inhalt. Blockiert keine Eingaben.
struct SupernovaEffect: ViewModifier {
    let trigger: Int

    @State private var progress: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { geo in
                    let side = max(geo.size.width, geo.size.height)
                    let fade = 1 - progress
                    ZStack {
                        Color.white
                            .opacity(Double(max(0, 1 - progress * 3.5)) * (reduceMotion ? 0.25 : 0.85))
                        if !reduceMotion, let nova = SpaceArt.supernova {
                            Image(uiImage: nova)
                                .resizable()
                                .frame(width: side, height: side)
                                .blendMode(.screen)
                                .scaleEffect(0.15 + progress * 1.35)
                                .opacity(Double(fade))
                            Circle()
                                .strokeBorder(Color.white.opacity(Double(fade) * 0.7), lineWidth: 2 + 10 * fade)
                                .frame(width: side, height: side)
                                .scaleEffect(0.05 + progress * 1.5)
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .opacity(progress >= 1 ? 0 : 1)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .onChange(of: trigger) { _, _ in
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) { progress = 0 }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(30))
                    withAnimation(.easeOut(duration: 1.7)) { progress = 1 }
                }
            }
    }
}

extension View {
    func supernova(trigger: Int) -> some View {
        modifier(SupernovaEffect(trigger: trigger))
    }
}

/// Funkeln auf einem Edelstein.
struct GemGlint: View {
    let seed: Int

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(0..<3, id: \.self) { index in
                    GemGlintStar(index: index, seed: seed, size: geo.size)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct GemGlintStar: View {
    let index: Int
    let seed: Int
    let size: CGSize

    @State private var lit = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        var rnd = SeededRandom(seed: UInt64(abs(seed) + index * 7 + 3) &* 6_700_417)
        _ = rnd.next()
        let x = size.width * (0.22 + 0.56 * rnd.next())
        let y = size.height * (0.22 + 0.56 * rnd.next())
        let side = min(size.width, size.height) * (0.12 + 0.14 * rnd.next())
        let duration = 1.6 + 1.6 * rnd.next()
        let delay = 2.4 * rnd.next()
        return SparkleShape()
            .fill(Color.white)
            .frame(width: side, height: side)
            .shadow(color: .white, radius: 3)
            .scaleEffect(lit ? 1 : 0.2)
            .rotationEffect(.degrees(lit ? 18 : 0))
            .opacity(lit ? 0.95 : 0)
            .position(x: x, y: y)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: duration).repeatForever(autoreverses: true).delay(delay)) {
                    lit = true
                }
            }
    }
}
