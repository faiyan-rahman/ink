import Combine
import InkCore
import PhotosUI
import SwiftUI
import UIKit

/// Wird in einer festen Größe gestaltet und dann passend skaliert. So sieht eine Karte
/// im Album genauso aus wie groß, nur kleiner.
private struct FixedSize<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        Color.clear
            .aspectRatio(width / height, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    content()
                        .frame(width: width, height: height)
                        .scaleEffect(proxy.size.width / width, anchor: .topLeading)
                }
            }
    }
}

/// Die Farbwelt einer Seltenheit.
struct RarityStyle {
    let background: LinearGradient
    let plate: LinearGradient
    let line: Color
    let ink: Color
    /// Leuchten beim Aufdecken.
    let glow: Color

    private static func gradient(_ colors: [UInt32], _ start: UnitPoint = .topLeading, _ end: UnitPoint = .bottomTrailing) -> LinearGradient {
        LinearGradient(colors: colors.map { Color(hex: $0) }, startPoint: start, endPoint: end)
    }

    static func of(_ rarity: CardRarity) -> RarityStyle {
        switch rarity {
        case .common:
            RarityStyle(
                background: gradient([0xF1EBDD, 0xEDE6D6]),
                plate: gradient([0xF8F4EA, 0xF8F4EA], .top, .bottom),
                line: Color(red: 0.35, green: 0.30, blue: 0.20).opacity(0.4),
                ink: Color(hex: 0x4A3F2B),
                glow: Color(hex: 0xF1EBDD))
        case .rare:
            RarityStyle(
                background: gradient([0x3F7F74, 0x2A5C56]),
                plate: gradient([0x2F6A62, 0x24524D], .top, .bottom),
                line: Color(red: 0.93, green: 0.89, blue: 0.75).opacity(0.6),
                ink: Color(hex: 0xF4ECD3),
                glow: Color(hex: 0x4FD1B5))
        case .epic:
            RarityStyle(
                background: gradient([0x1B1D4A, 0x0C0D26, 0x23194E]),
                plate: gradient([0x171A40, 0x0E0F2A], .top, .bottom),
                line: Color(red: 0.75, green: 0.80, blue: 1).opacity(0.75),
                ink: Color(hex: 0xE6ECFF),
                glow: Color(hex: 0x8A7BFF))
        case .legendary:
            RarityStyle(
                background: gradient([0xF9E7A8, 0xC9993F, 0xFFF3C4, 0xB5822D, 0xF6DC8C, 0xA87625]),
                plate: gradient([0xFBEDBB, 0xE4C272], .top, .bottom),
                line: Color(red: 0.27, green: 0.18, blue: 0.02).opacity(0.55),
                ink: Color(hex: 0x3B2704),
                glow: Color(hex: 0xFFD766))
        }
    }
}

/// Eine Sammelkarte: Rahmen je Seltenheit, Bildfenster, Namensschild und Nummer.
struct CollectionCardView: View {
    let card: Collectible
    let total: Int
    /// Neigung von -1 bis 1. Bewegt die Folie.
    let tilt: CGSize

    @State private var imageTick = 0

    private var style: RarityStyle { RarityStyle.of(card.rarity) }

    var body: some View {
        FixedSize(width: 270, height: 392) {
            face
        }
        .shadow(color: .black.opacity(0.55), radius: 14, y: 10)
        .id(imageTick)
        .onReceive(NotificationCenter.default.publisher(for: .pageImageArrived)) { _ in
            imageTick += 1
        }
    }

    private var shineStart: UnitPoint {
        UnitPoint(x: 0.0 + tilt.width * 0.6, y: 0.0 + tilt.height * 0.6)
    }

    private var shineEnd: UnitPoint {
        UnitPoint(x: 1.0 + tilt.width * 0.6, y: 1.0 + tilt.height * 0.6)
    }

    private var face: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return ZStack(alignment: .top) {
            shape.fill(style.background)
            foil
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(style.line, lineWidth: 1)
                .padding(7)
            VStack(spacing: 0) {
                header
                    .frame(height: 22)
                    .padding(.horizontal, 7)
                photo
                    .frame(height: 272)
                    .padding(.top, 2)
                plate
                    .frame(height: 64)
                    .padding(.top, 7)
            }
            .padding(11)
        }
        .frame(width: 270, height: 392)
        .clipShape(shape)
    }

    /// Der Stoff des Rahmens: Papier, Muster, Silber- oder Goldfolie.
    @ViewBuilder
    private var foil: some View {
        switch card.rarity {
        case .common:
            Canvas { context, size in
                var lines = Path()
                var x = -size.height
                while x < size.width {
                    lines.move(to: CGPoint(x: x, y: size.height))
                    lines.addLine(to: CGPoint(x: x + size.height, y: 0))
                    x += 7
                }
                context.stroke(lines, with: .color(Color(red: 0.47, green: 0.39, blue: 0.24).opacity(0.08)), lineWidth: 1)
            }
        case .rare:
            Canvas { context, size in
                var y = 8.0
                while y < size.height {
                    var x = 8.0
                    while x < size.width {
                        context.fill(
                            Path(ellipseIn: CGRect(x: x - 1.3, y: y - 1.3, width: 2.6, height: 2.6)),
                            with: .color(Color(red: 1, green: 0.96, blue: 0.82).opacity(0.14)))
                        x += 16
                    }
                    y += 16
                }
            }
        case .epic:
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.3),
                    .init(color: Color(red: 0.63, green: 0.75, blue: 1).opacity(0.24), location: 0.45),
                    .init(color: Color(red: 0.92, green: 0.78, blue: 1).opacity(0.18), location: 0.52),
                    .init(color: .clear, location: 0.66),
                ],
                startPoint: shineStart, endPoint: shineEnd)
        case .legendary:
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.22),
                    .init(color: Color(red: 1, green: 0.47, blue: 0.75).opacity(0.26), location: 0.36),
                    .init(color: Color(red: 0.47, green: 0.9, blue: 1).opacity(0.26), location: 0.46),
                    .init(color: Color(red: 0.75, green: 1, blue: 0.67).opacity(0.22), location: 0.55),
                    .init(color: .clear, location: 0.7),
                ],
                startPoint: shineStart, endPoint: shineEnd)
        }
    }

    private var header: some View {
        HStack {
            Text("ESRO COLLECTION")
            Spacer()
            Text("Nº " + String(format: "%03d", card.number))
                .monospacedDigit()
        }
        .font(.system(size: 9.5, weight: .semibold))
        .tracking(1.5)
        .foregroundStyle(style.ink)
    }

    private var photo: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return ZStack {
            if card.kind == .figure {
                // Figur: freigestellt vor einem ruhigen Verlauf in der Farbe der Seltenheit.
                LinearGradient(
                    colors: [style.glow.opacity(0.55), Color(hex: 0x14131B)],
                    startPoint: .top, endPoint: .bottom)
            } else {
                Color(hex: 0x1A1922)
            }
            if let image = PageImages.shared.image(card.imageID) {
                if card.kind == .figure {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(14)
                } else {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 248, height: 272)
                        .clipped()
                }
            }
            if card.rarity == .legendary {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.25),
                        .init(color: .white.opacity(0.75), location: 0.45),
                        .init(color: .clear, location: 0.62),
                    ],
                    startPoint: shineStart, endPoint: shineEnd)
                    .blendMode(.softLight)
            }
        }
        .frame(width: 248, height: 272)
        .clipShape(shape)
        .overlay(shape.strokeBorder(style.line, lineWidth: 1))
    }

    private var plate: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let pips = CardRarity.allCases.firstIndex(of: card.rarity).map { $0 + 1 } ?? 1
        return VStack(spacing: 6) {
            Text(card.title)
                .font(.system(size: 18, design: .serif).italic())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 10)
            HStack(spacing: 5) {
                Text(card.rarity.name.uppercased())
                    .font(.system(size: 8.5, weight: .semibold))
                    .tracking(1.6)
                HStack(spacing: 2) {
                    ForEach(0..<pips, id: \.self) { _ in
                        Circle().frame(width: 4, height: 4)
                    }
                }
            }
            .opacity(0.75)
        }
        .foregroundStyle(style.ink)
        .frame(width: 248, height: 64)
        .background(style.plate, in: shape)
        .overlay(shape.strokeBorder(style.line, lineWidth: 1))
    }
}

/// Ein Platz im Album, für eine Karte, die noch fehlt.
struct MissingCardView: View {
    let number: Int

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        FixedSize(width: 270, height: 392) {
            ZStack {
                shape.fill(Color(hex: 0x14131B))
                shape.strokeBorder(Color.white.opacity(0.1), style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))
                    .padding(8)
                VStack(spacing: 10) {
                    Text("Nº " + String(format: "%03d", number))
                        .font(.system(size: 26, design: .serif).italic())
                        .foregroundStyle(.white.opacity(0.35))
                    Text("NOCH NICHT GEZOGEN")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.6)
                        .foregroundStyle(.white.opacity(0.25))
                }
            }
            .frame(width: 270, height: 392)
        }
    }
}

/// Die Rückseite: was man vor dem Aufdecken sieht.
struct CardBackView: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        FixedSize(width: 270, height: 392) {
            ZStack {
                shape.fill(
                    LinearGradient(
                        colors: [Color(hex: 0x1C1A52), Color(hex: 0x0E0F33), Color(hex: 0x2C1F73)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                StarDots(count: 46, seed: 7, color: .white.opacity(0.55))
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color(hex: 0xCDB27A).opacity(0.7), lineWidth: 1)
                    .padding(9)
                VStack(spacing: 14) {
                    PlanetView(kind: .ring, animated: false)
                        .frame(width: 110, height: 110)
                    Text("Esro Collection")
                        .font(.system(size: 20, design: .serif).italic())
                        .foregroundStyle(Color(hex: 0xE8D6A6))
                }
            }
            .frame(width: 270, height: 392)
            .clipShape(shape)
        }
        .shadow(color: .black.opacity(0.55), radius: 14, y: 10)
    }
}

/// Das Päckchen: schimmernde Folie mit gezackter Naht oben und unten.
struct CardPackView: View {
    /// Wird `true`, wenn die obere Naht abgerissen ist.
    var isTorn = false
    let week: Int?

    var body: some View {
        FixedSize(width: 250, height: 392) {
            ZStack(alignment: .top) {
                LinearGradient(
                    stops: [
                        .init(color: Color(hex: 0x10123A), location: 0),
                        .init(color: Color(hex: 0x2C2A8F), location: 0.22),
                        .init(color: Color(hex: 0x6A4DD6), location: 0.38),
                        .init(color: Color(hex: 0x1B6F9C), location: 0.52),
                        .init(color: Color(hex: 0x191A55), location: 0.68),
                        .init(color: Color(hex: 0x3D2A92), location: 0.84),
                        .init(color: Color(hex: 0x0E0F33), location: 1),
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { context, size in
                    var x = 0.0
                    while x < size.width {
                        context.stroke(
                            Path { path in
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x + 6, y: size.height))
                            },
                            with: .color(.white.opacity(0.05)), lineWidth: 1)
                        x += 9
                    }
                }
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.35),
                        .init(color: .white.opacity(0.34), location: 0.46),
                        .init(color: .clear, location: 0.58),
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
                VStack(spacing: 9) {
                    Text("Lernpäckchen")
                        .font(.system(size: 36, design: .serif).italic())
                        .foregroundStyle(.white)
                        .shadow(color: Color(red: 0.63, green: 0.67, blue: 1).opacity(0.8), radius: 7, y: 2)
                    Text("\(CardPacks.cardsPerPack) KARTEN")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(3)
                        .foregroundStyle(.white.opacity(0.8))
                    PlanetView(kind: .ring, animated: false)
                        .frame(width: 120, height: 120)
                        .padding(.top, 14)
                }
                .padding(.top, 104)
                VStack {
                    Crimp().opacity(isTorn ? 0 : 1)
                    Spacer()
                    Crimp().scaleEffect(y: -1)
                }
            }
            .frame(width: 250, height: 392)
            .clipped()
        }
        .shadow(color: .black.opacity(0.7), radius: 18, y: 14)
    }
}

/// Die gezackte, silbrig geriffelte Schweißnaht.
private struct Crimp: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x8D8FC9), Color(hex: 0x43457F)], startPoint: .top, endPoint: .bottom)
            Canvas { context, size in
                var x = 0.0
                while x < size.width {
                    context.fill(Path(CGRect(x: x, y: 0, width: 2, height: size.height)), with: .color(.white.opacity(0.32)))
                    context.fill(Path(CGRect(x: x + 2, y: 0, width: 3, height: size.height)), with: .color(.black.opacity(0.28)))
                    x += 5
                }
            }
        }
        .frame(height: 24)
        .clipShape(CrimpEdge())
    }
}

private struct CrimpEdge: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: .zero)
        path.addLine(to: CGPoint(x: rect.maxX, y: 0))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        let teeth = 25
        for tooth in stride(from: teeth * 2 - 1, through: 0, by: -1) {
            let x = rect.width * CGFloat(tooth) / CGFloat(teeth * 2)
            path.addLine(to: CGPoint(x: x, y: tooth % 2 == 0 ? rect.maxY : rect.maxY * 0.88))
        }
        path.closeSubpath()
        return path
    }
}

struct PackCard: Identifiable {
    let id = UUID()
    let item: Collectible
    /// Das wievielte Exemplar das jetzt ist: 1 = neu.
    let copyNumber: Int
}

struct PackRequest: Identifiable {
    let id = UUID()
    let cards: [PackCard]
}

/// Päckchen öffnen: aufreißen, dann Karte für Karte umdrehen.
struct PackOpeningView: View {
    let cards: [PackCard]

    private enum Stage {
        case sealed, tearing, cards
    }

    @State private var stage = Stage.sealed
    @State private var revealed: Set<UUID> = []
    @State private var legendaryBurst = 0
    @State private var tearProgress: CGFloat = 0
    @State private var isBreathing = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var allRevealed: Bool { revealed.count == cards.count }

    private var bestRevealed: CardRarity? {
        cards.filter { revealed.contains($0.id) }.map(\.item.rarity).max()
    }

    var body: some View {
        ZStack {
            Color(hex: 0x08070C).ignoresSafeArea()
            // Das Licht nimmt die Farbe der besten aufgedeckten Karte an.
            RadialGradient(
                colors: [(bestRevealed.map { RarityStyle.of($0).glow } ?? Color(red: 0.5, green: 0.45, blue: 1)).opacity(0.32), .clear],
                center: .center, startRadius: 20, endRadius: 520)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.6), value: bestRevealed)

            switch stage {
            case .sealed, .tearing:
                sealedPack
            case .cards:
                cardRow
            }
        }
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.impact(weight: .heavy), trigger: stage == .cards)
        .onAppear { isBreathing = true }
    }

    // MARK: Aufreißen

    private var sealedPack: some View {
        VStack(spacing: 26) {
            CardPackView(isTorn: stage == .tearing, week: nil)
                .frame(maxWidth: 300)
                .scaleEffect(isBreathing ? 1.02 : 0.98)
                .animation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true), value: isBreathing)
                .rotationEffect(.degrees(Double(tearProgress) * 3))
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            tearProgress = min(1, abs(value.translation.width) / 170)
                            if tearProgress >= 1 { tear() }
                        }
                        .onEnded { _ in
                            if stage == .sealed {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { tearProgress = 0 }
                            }
                        })
                .onTapGesture { tear() }
            Text("Über das Päckchen wischen oder tippen")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.6))
        }
        .padding(30)
    }

    private func tear() {
        guard stage == .sealed else { return }
        stage = .tearing
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            withAnimation(.spring(response: 0.55, dampingFraction: 0.8)) { stage = .cards }
        }
    }

    // MARK: Aufdecken

    private var cardRow: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 10)
            Group {
                if sizeClass == .compact {
                    VStack(spacing: 10) {
                        ForEach(cards) { card in
                            RevealingCard(card: card, total: cards.count, isRevealed: revealed.contains(card.id)) {
                                reveal(card)
                            }
                            .frame(maxHeight: 210)
                        }
                    }
                } else {
                    HStack(spacing: 22) {
                        ForEach(cards) { card in
                            RevealingCard(card: card, total: cards.count, isRevealed: revealed.contains(card.id)) {
                                reveal(card)
                            }
                            .frame(maxWidth: 290)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            Spacer(minLength: 10)
            Button {
                if allRevealed {
                    dismiss()
                } else {
                    let hidden = cards.filter { !revealed.contains($0.id) }
                    if hidden.contains(where: { $0.item.rarity == .legendary }) { legendaryBurst += 1 }
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.75)) {
                        revealed = Set(cards.map(\.id))
                    }
                }
            } label: {
                Text(allRevealed ? "Ins Album" : "Alle aufdecken").frame(minWidth: 180)
            }
            .buttonStyle(.borderedProminent)
            .tint(Esro.indigo)
            .controlSize(.large)
            .padding(.bottom, 24)
        }
        .supernova(trigger: legendaryBurst)
        .transition(.scale(scale: 0.7).combined(with: .opacity))
    }

    private func reveal(_ card: PackCard) {
        if card.item.rarity == .legendary, !revealed.contains(card.id) { legendaryBurst += 1 }
        withAnimation(.spring(response: 0.6, dampingFraction: 0.75)) {
            _ = revealed.insert(card.id)
        }
    }
}

/// Eine Karte im Päckchen: erst die Rückseite, dann dreht sie sich um.
private struct RevealingCard: View {
    let card: PackCard
    let total: Int
    let isRevealed: Bool
    let onReveal: () -> Void

    private var isSpecial: Bool { card.item.rarity >= .epic }

    var body: some View {
        ZStack {
            // Besondere Karten strahlen.
            if isSpecial, isRevealed {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(RarityStyle.of(card.item.rarity).glow)
                    .blur(radius: 30)
                    .opacity(0.7)
                    .padding(6)
                    .transition(.opacity)
            }
            ZStack {
                CardBackView()
                    .opacity(isRevealed ? 0 : 1)
                CollectionCardView(card: card.item, total: total, tilt: .zero)
                    .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                    .opacity(isRevealed ? 1 : 0)
            }
            .rotation3DEffect(.degrees(isRevealed ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .contentShape(Rectangle())
            .onTapGesture(perform: onReveal)

            if isRevealed {
                VStack {
                    HStack {
                        Spacer()
                        badge
                    }
                    Spacer()
                }
                .padding(8)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .sensoryFeedback(trigger: isRevealed) { _, revealed in
            guard revealed else { return nil }
            let feedback: SensoryFeedback = isSpecial ? .success : .impact(weight: .medium)
            return feedback
        }
    }

    private var badge: some View {
        Text(card.copyNumber == 1 ? "NEU" : "DOPPELT ×\(card.copyNumber)")
            .font(.system(size: 10, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(card.copyNumber == 1 ? Color(hex: 0x3B2704) : .white)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(card.copyNumber == 1 ? Color(hex: 0xFFD766) : Color.black.opacity(0.75), in: Capsule())
    }
}

// MARK: - Hochladen

/// Bilder einmal hochladen, gleich mehrere auf einmal. Danach muss man sie ziehen.
struct AddCollectibleSheet: View {
    let model: LibraryModel

    private struct Draft: Identifiable {
        let id = UUID()
        var title = ""
        let image: UIImage
        let data: Data
    }

    @State private var kind = Collectible.Kind.card
    @State private var rarity = CardRarity.common
    @State private var isPublic = true
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showPhotos = false
    @State private var drafts: [Draft] = []
    @State private var isWorking = false
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Art", selection: $kind) {
                        Text("Bild").tag(Collectible.Kind.card)
                        Text("Figur").tag(Collectible.Kind.figure)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(kind == .card
                        ? "Füllt das ganze Fenster der Karte, ideal für Landschaften und Illustrationen. Hochformat wirkt am besten."
                        : "Wird automatisch freigestellt und steht zusätzlich im Regal, zum Beispiel ein Teddy oder ein Spielzeugauto. Ein schlichter Hintergrund gelingt am besten.")
                }
                Section {
                    Picker("Seltenheit", selection: $rarity) {
                        ForEach(CardRarity.allCases, id: \.self) { option in
                            Text(option.name).tag(option)
                        }
                    }
                } footer: {
                    Text("Gilt für alle Bilder, die du jetzt auswählst. Die schönsten Bilder verdienen die höchste Stufe: Legendäres zieht man nur selten.")
                }
                if model.isAppAdmin {
                    Section {
                        Toggle("Für alle verfügbar", isOn: $isPublic).tint(Esro.indigo)
                    } footer: {
                        Text("Jeder, der die App nutzt, kann diese Bilder dann sammeln und laden. Lade nur Bilder hoch, die du weitergeben darfst.")
                    }
                }
                Section {
                    Button("Bilder auswählen", systemImage: "photo.on.rectangle") { showPhotos = true }
                        .disabled(isWorking)
                    if isWorking {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Wird vorbereitet …")
                        }
                    }
                }
                if !drafts.isEmpty {
                    Section("Namen") {
                        ForEach($drafts) { $draft in
                            HStack(spacing: 12) {
                                Image(uiImage: draft.image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 50, height: 64)
                                TextField("Name", text: $draft.title)
                            }
                        }
                        .onDelete { drafts.remove(atOffsets: $0) }
                    }
                }
                if failed {
                    Text("Nicht alle Bilder konnten geladen werden.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Neue Sammelstücke")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        Task { await save() }
                    }
                    .disabled(drafts.isEmpty || isWorking)
                }
            }
            .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: 30, matching: .images)
            .onChange(of: photoItems) { _, items in
                guard !items.isEmpty else { return }
                photoItems = []
                Task { await load(items) }
            }
        }
    }

    private func load(_ items: [PhotosPickerItem]) async {
        isWorking = true
        failed = false
        defer { isWorking = false }
        let chosenKind = kind
        for item in items {
            guard let raw = try? await item.loadTransferable(type: Data.self) else {
                failed = true
                continue
            }
            let prepared: Data? = await Task.detached(priority: .userInitiated) { () -> Data? in
                if chosenKind == .card { return ImageCutout.preparedPhoto(raw)?.data }
                guard let sticker = ImageCutout.preparedSticker(raw) else { return nil }
                // Kein klares Motiv gefunden: lieber das ganze Bild als gar nichts.
                return (try? ImageCutout.removingBackground(from: sticker)) ?? sticker
            }.value
            guard let prepared, let image = UIImage(data: prepared) else {
                failed = true
                continue
            }
            drafts.append(Draft(image: image, data: prepared))
        }
    }

    private func save() async {
        isWorking = true
        defer { isWorking = false }
        for draft in drafts {
            guard let id = await model.addImage(draft.data) else {
                failed = true
                return
            }
            model.study.addCollectible(
                kind: kind, title: draft.title, imageID: id, rarity: rarity,
                isPublished: model.isAppAdmin && isPublic)
        }
        dismiss()
    }
}

struct EditCollectibleSheet: View {
    let study: StudyModel
    let item: Collectible

    @State private var title: String
    @State private var rarity: CardRarity
    @Environment(\.dismiss) private var dismiss

    init(study: StudyModel, item: Collectible) {
        self.study = study
        self.item = item
        _title = State(initialValue: item.title)
        _rarity = State(initialValue: item.rarity)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $title)
                Picker("Seltenheit", selection: $rarity) {
                    ForEach(CardRarity.allCases, id: \.self) { option in
                        Text(option.name).tag(option)
                    }
                }
            }
            .navigationTitle("Nº " + String(format: "%03d", item.number))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        study.update(item, title: title, rarity: rarity)
                        dismiss()
                    }
                }
            }
        }
    }
}
