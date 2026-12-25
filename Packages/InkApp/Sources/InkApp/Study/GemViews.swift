import CoreMotion
import InkCore
import SwiftUI
import UIKit

/// Die fertig gerechneten Bilder der Steine.
enum GemArt {
    /// So viele Lichtzustände hat jeder Stein.
    static let frameCount = 4

    static func load(_ gem: String, frame: Int) -> UIImage? {
        guard let url = SpaceArt.url("gem-\(gem)-\(frame)", "webp") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    /// Der raue Felsen, in dem neue Steine stecken.
    @MainActor static var geode: UIImage? { SpaceArt.image("gem-geode-0", "webp") }
}

/// Merkt sich, welche Steine schon aufgeschlagen wurden (auf diesem Gerät).
@MainActor
@Observable
final class GemLedger {
    static let shared = GemLedger()

    private static let key = "esro.gems.opened"
    private var opened: Set<String>

    private init() {
        opened = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
    }

    func isOpened(_ id: String) -> Bool {
        opened.contains(id)
    }

    func open(_ id: String) {
        opened.insert(id)
        UserDefaults.standard.set(Array(opened), forKey: Self.key)
    }
}

/// Wie das Gerät gerade gehalten wird. Läuft nur, solange jemand zusieht.
/// Absichtlich nicht beobachtbar: Die Steine lesen den Wert ohnehin in jedem Bild.
@MainActor
final class TiltSensor {
    static let shared = TiltSensor()

    private let manager = CMMotionManager()
    private var users = 0
    private(set) var x = 0.0
    private(set) var y = 0.0

    func retain() {
        users += 1
        guard users == 1, manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(to: .main) { motion, _ in
            guard let gravity = motion?.gravity else { return }
            let gx = gravity.x, gy = gravity.y
            Task { @MainActor in TiltSensor.shared.update(x: gx, y: gy) }
        }
    }

    func release() {
        users = max(0, users - 1)
        if users == 0 { manager.stopDeviceMotionUpdates() }
    }

    private func update(x newX: Double, y newY: Double) {
        // Glätten, damit der Schimmer fließt statt zu zittern.
        x += (newX - x) * 0.18
        y += (newY - y) * 0.18
    }
}

/// Ein Stein, der lebt: Zwischen den Lichtzuständen wird überblendet. Die Zeit
/// lässt ihn langsam schimmern, Kippen des Geräts oder der Finger treiben es schneller.
struct ShimmerGem: View {
    let frames: [UIImage]
    var seed = 0
    var scrub = 0.0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let frames = self.frames, scrub = self.scrub
        let offset = Double(abs(seed) % 17) * 0.37
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: frames.count < 2)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
            let sensor = TiltSensor.shared
            let phase = time * 0.16 + offset + sensor.x * 2.6 + sensor.y * 1.9 + scrub
            let count = max(frames.count, 1)
            let wrapped = phase - (phase / Double(count)).rounded(.down) * Double(count)
            let lower = min(Int(wrapped), count - 1)
            let raw = wrapped - Double(lower)
            let blend = raw * raw * (3 - 2 * raw)
            ZStack {
                if frames.indices.contains(lower) {
                    Image(uiImage: frames[lower])
                        .resizable()
                        .scaledToFit()
                    Image(uiImage: frames[(lower + 1) % count])
                        .resizable()
                        .scaledToFit()
                        .opacity(blend)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Leichtes Glimmen: Hier wartet etwas.
struct SealedPulse: ViewModifier {
    @State private var lit = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .shadow(color: Esro.visor.opacity(lit ? 0.75 : 0.2), radius: lit ? 16 : 6)
            .overlay(alignment: .topTrailing) {
                SparkleShape()
                    .fill(Esro.visor)
                    .frame(width: 16, height: 16)
                    .scaleEffect(lit ? 1.1 : 0.6)
                    .padding(8)
            }
            .onAppear {
                guard !reduceMotion else {
                    lit = true
                    return
                }
                withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { lit = true }
            }
    }
}

/// Risse, die sich über den Felsen ziehen. Koordinaten im Bild, 0 bis 1.
private struct GeodeCracks: Shape {
    let hits: Int

    private static let lines: [[CGPoint]] = [
        [CGPoint(x: 0.50, y: 0.50), CGPoint(x: 0.44, y: 0.41), CGPoint(x: 0.48, y: 0.33), CGPoint(x: 0.41, y: 0.24)],
        [CGPoint(x: 0.50, y: 0.50), CGPoint(x: 0.60, y: 0.54), CGPoint(x: 0.66, y: 0.47), CGPoint(x: 0.78, y: 0.50)],
        [CGPoint(x: 0.50, y: 0.50), CGPoint(x: 0.42, y: 0.61), CGPoint(x: 0.33, y: 0.60), CGPoint(x: 0.26, y: 0.70)],
        [CGPoint(x: 0.50, y: 0.50), CGPoint(x: 0.56, y: 0.40), CGPoint(x: 0.66, y: 0.34), CGPoint(x: 0.70, y: 0.25)],
        [CGPoint(x: 0.50, y: 0.50), CGPoint(x: 0.55, y: 0.64), CGPoint(x: 0.50, y: 0.74), CGPoint(x: 0.57, y: 0.82)],
        [CGPoint(x: 0.50, y: 0.50), CGPoint(x: 0.36, y: 0.47), CGPoint(x: 0.28, y: 0.40), CGPoint(x: 0.16, y: 0.44)],
    ]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for line in Self.lines.prefix(hits * 2) {
            for (index, point) in line.enumerated() {
                let spot = CGPoint(x: rect.minX + point.x * rect.width, y: rect.minY + point.y * rect.height)
                if index == 0 { path.move(to: spot) } else { path.addLine(to: spot) }
            }
        }
        return path
    }
}

/// Ein Splitter des Felsens: ein Dreieck von der Mitte zum Rand.
private struct ShardShape: Shape {
    let a: CGPoint
    let b: CGPoint

    func path(in rect: CGRect) -> Path {
        func place(_ point: CGPoint) -> CGPoint {
            CGPoint(x: rect.minX + point.x * rect.width, y: rect.minY + point.y * rect.height)
        }
        var path = Path()
        path.move(to: place(CGPoint(x: 0.5, y: 0.5)))
        path.addLine(to: place(a))
        path.addLine(to: place(b))
        path.closeSubpath()
        return path
    }
}

/// Der Bereich des Sockels. Er bleibt stehen, wenn der Felsen zerspringt.
private struct StandBand: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY + rect.height * 0.85, width: rect.width, height: rect.height * 0.15))
    }
}

/// Aufschlagen: Dreimal tippen, der Felsen reißt auf, und der Stein kommt ans Licht.
struct GeodeStage: View {
    let frames: [UIImage]
    let onOpened: () -> Void

    private static let hitsNeeded = 3
    /// Die Splitter. Unterkante endet über dem Sockel, der bleibt stehen.
    private static let rim: [CGPoint] = [
        CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 0.42),
        CGPoint(x: 1, y: 0.85), CGPoint(x: 0.5, y: 0.85), CGPoint(x: 0, y: 0.85), CGPoint(x: 0, y: 0.42),
    ]

    @State private var hits = 0
    @State private var shake = 0.0
    @State private var shattered = false
    @State private var burst = 0
    @State private var gemVisible = false

    var body: some View {
        VStack(spacing: 18) {
            stage
                .aspectRatio(420.0 / 500.0, contentMode: .fit)
                .contentShape(Rectangle())
                .onTapGesture { hit() }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Stein aufschlagen")
            HStack(spacing: 8) {
                ForEach(0..<Self.hitsNeeded, id: \.self) { index in
                    Circle()
                        .fill(index < hits ? Esro.visor : Color.white.opacity(0.2))
                        .frame(width: 8, height: 8)
                }
            }
            Text("Tippe auf den Stein")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.6))
                .opacity(shattered ? 0 : 1)
        }
        .supernova(trigger: burst)
        .sensoryFeedback(.impact(weight: .heavy), trigger: hits)
        .sensoryFeedback(.success, trigger: burst)
    }

    private var stage: some View {
        ZStack {
            if !frames.isEmpty {
                ShimmerGem(frames: frames, seed: 3)
                    .scaleEffect(gemVisible ? 1 : 0.72, anchor: .bottom)
                    .opacity(gemVisible ? 1 : 0)
                    .blur(radius: gemVisible ? 0 : 8)
            }
            if let geode = GemArt.geode {
                rock(geode)
            }
        }
    }

    @ViewBuilder
    private func rock(_ geode: UIImage) -> some View {
        let image = Image(uiImage: geode).resizable()
        if shattered {
            image
                .clipShape(StandBand())
                .opacity(gemVisible ? 0 : 1)
            ForEach(Self.rim.indices, id: \.self) { index in
                let a = Self.rim[index]
                let b = Self.rim[(index + 1) % Self.rim.count]
                let dx = (a.x + b.x) / 2 - 0.5
                let dy = (a.y + b.y) / 2 - 0.5
                image
                    .clipShape(ShardShape(a: a, b: b))
                    .offset(x: gemVisible ? dx * 620 : 0, y: gemVisible ? dy * 620 + 120 : 0)
                    .rotationEffect(.degrees(gemVisible ? Double(index % 2 == 0 ? 70 : -80) : 0))
                    .opacity(gemVisible ? 0 : 1)
            }
        } else {
            image
                .overlay {
                    GeodeCracks(hits: hits)
                        .stroke(Color(hex: 0xFFE7B0), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .shadow(color: Esro.visor, radius: 9)
                        .shadow(color: Esro.visor, radius: 3)
                }
                .rotationEffect(.degrees(shake), anchor: .bottom)
        }
    }

    private func hit() {
        guard !shattered else { return }
        hits += 1
        guard hits >= Self.hitsNeeded else {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { shake = hits % 2 == 0 ? 3.5 : -3.5 }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(20))
                withAnimation(.spring(response: 0.28, dampingFraction: 0.22)) { shake = 0 }
            }
            return
        }
        shattered = true
        burst += 1
        withAnimation(.easeOut(duration: 0.9)) { gemVisible = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.7))
            withAnimation(.easeInOut(duration: 0.4)) { onOpened() }
        }
    }
}
