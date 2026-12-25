import InkCore
import SwiftUI

/// Wissenskarte: ein Gedankennetz auf dunklem Grund. Je mehr Verbindungen ein Punkt
/// hat, desto größer ist er. Antippen hebt ihn und seine Nachbarn hervor.
struct KnowledgeMapView: View {
    let model: LibraryModel
    let onOpenNotebook: (UUID) -> Void
    let onSelectFolder: (UUID) -> Void

    @State private var positions: [UUID: InkPoint] = [:]
    @State private var graph: KnowledgeGraph?
    @State private var scale: CGFloat = 1
    @State private var settledScale: CGFloat = 1
    @State private var offset = CGSize.zero
    @State private var settledOffset = CGSize.zero
    @State private var selectedID: UUID?
    @State private var draggedID: UUID?
    @State private var dragStartPoint: InkPoint?
    @State private var isLinking = false
    @State private var linkStart: UUID?
    @State private var openDeck: Deck?

    private var study: StudyModel { model.study }

    private static let background = Color(hex: 0x1B1B1D)

    private var source: KnowledgeGraph {
        KnowledgeGraph(
            folders: model.folders,
            notebooks: model.notebooks,
            pages: model.pages,
            decks: study.decks,
            links: study.links)
    }

    var body: some View {
        GeometryReader { proxy in
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            ZStack {
                Self.background.ignoresSafeArea()
                if let graph {
                    if graph.nodes.isEmpty {
                        Text("Lege Notizbücher, Kapitel oder Kartenstapel an, dann wächst hier dein Netz.")
                            .font(.subheadline)
                            .foregroundStyle(Color.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                            .padding(40)
                    } else {
                        canvas(graph, center: center)
                            .contentShape(Rectangle())
                            .gesture(dragGesture(graph, center: center))
                            .simultaneousGesture(zoomGesture)
                    }
                } else {
                    ProgressView().tint(.white)
                }
            }
        }
        .navigationTitle("Wissenskarte")
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: $isLinking) {
                    Label("Verbinden", systemImage: "link")
                }
                .toggleStyle(.button)
            }
        }
        .overlay(alignment: .bottom) {
            bottomBar
                .padding(.bottom, 20)
        }
        .onChange(of: isLinking) { _, _ in
            linkStart = nil
            selectedID = nil
        }
        .task(id: signature) {
            await arrange()
        }
        .sheet(item: $openDeck) { deck in
            DeckDetailSheet(model: model, deck: deck)
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        if isLinking {
            hint(linkStart == nil ? "Tippe auf den ersten Punkt" : "Tippe auf den zweiten Punkt. Dieselbe Verbindung noch einmal entfernt sie.")
        } else if let graph, let node = graph.nodes.first(where: { $0.id == selectedID }) {
            HStack(spacing: 12) {
                Text(node.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Button("Öffnen") { open(node) }
                    .buttonStyle(.borderedProminent)
                    .tint(Esro.indigo)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .environment(\.colorScheme, .dark)
            .esroGlass(in: Capsule())
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .environment(\.colorScheme, .dark)
            .esroGlass(in: Capsule())
    }

    /// Ändert sich, sobald das Netz neu angeordnet werden muss.
    private var signature: [UUID] {
        let current = source
        return current.nodes.map(\.id) + current.edges.map(\.from) + current.edges.map(\.to)
    }

    private func arrange() async {
        let current = source
        let result = await Task.detached(priority: .userInitiated) { current.layout() }.value
        graph = current
        withAnimation(.spring(response: 0.7, dampingFraction: 0.85)) { positions = result }
    }

    // MARK: Zeichnen

    private func screenPoint(_ id: UUID, center: CGPoint) -> CGPoint? {
        guard let point = positions[id] else { return nil }
        return CGPoint(
            x: center.x + offset.width + CGFloat(point.x) * scale,
            y: center.y + offset.height + CGFloat(point.y) * scale)
    }

    private struct Dot {
        let id: UUID
        let point: CGPoint
        let radius: CGFloat
        let title: String
        let emphasis: Double
        let isSelected: Bool
        let showsLabel: Bool
    }

    private struct Line {
        let from: CGPoint
        let to: CGPoint
        let isManual: Bool
        let emphasis: Double
    }

    private func degrees(_ graph: KnowledgeGraph) -> [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for edge in graph.edges {
            counts[edge.from, default: 0] += 1
            counts[edge.to, default: 0] += 1
        }
        return counts
    }

    /// Punkt und Nachbarn bleiben hell, alles andere tritt zurück.
    private func highlighted(_ graph: KnowledgeGraph) -> Set<UUID>? {
        guard let focus = linkStart ?? selectedID else { return nil }
        var set: Set<UUID> = [focus]
        for edge in graph.edges {
            if edge.from == focus { set.insert(edge.to) }
            if edge.to == focus { set.insert(edge.from) }
        }
        return set
    }

    private func radius(degree: Int) -> CGFloat {
        min(15, 4.5 + CGFloat(degree).squareRoot() * 2.6)
    }

    private func canvas(_ graph: KnowledgeGraph, center: CGPoint) -> some View {
        let counts = degrees(graph)
        let focus = highlighted(graph)
        let zoom = scale
        let lines = graph.edges.compactMap { edge -> Line? in
            guard let from = screenPoint(edge.from, center: center),
                  let to = screenPoint(edge.to, center: center)
            else { return nil }
            let lit = focus.map { $0.contains(edge.from) && $0.contains(edge.to) } ?? true
            return Line(from: from, to: to, isManual: edge.isManual, emphasis: lit ? 1 : 0.18)
        }
        let dots = graph.nodes.compactMap { node -> Dot? in
            guard let point = screenPoint(node.id, center: center) else { return nil }
            let degree = counts[node.id] ?? 0
            let lit = focus?.contains(node.id) ?? true
            return Dot(
                id: node.id,
                point: point,
                radius: radius(degree: degree),
                title: node.title,
                emphasis: lit ? 1 : 0.25,
                isSelected: node.id == (linkStart ?? selectedID),
                // Beim Herauszoomen nur die Knotenpunkte beschriften, sonst wird es unlesbar.
                showsLabel: lit && (zoom > 0.8 || degree >= 4 || focus != nil))
        }
        let accent = Esro.indigo
        return Canvas { context, _ in
            for line in lines {
                var path = Path()
                path.move(to: line.from)
                path.addLine(to: line.to)
                let shade = line.isManual ? accent : Color.white
                let opacity = (line.isManual ? 0.8 : 0.26) * line.emphasis
                context.stroke(path, with: .color(shade.opacity(opacity)), lineWidth: line.isManual ? 1.6 : 1)
            }
            for dot in dots {
                let rect = CGRect(
                    x: dot.point.x - dot.radius, y: dot.point.y - dot.radius,
                    width: dot.radius * 2, height: dot.radius * 2)
                let fill = dot.isSelected ? accent : Color(white: 0.62)
                context.fill(Path(ellipseIn: rect), with: .color(fill.opacity(dot.emphasis)))
                if dot.showsLabel {
                    let label = Text(dot.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.78 * dot.emphasis))
                    context.draw(label, at: CGPoint(x: dot.point.x, y: dot.point.y + dot.radius + 9))
                }
            }
        }
    }

    // MARK: Bedienen

    /// Der Punkt unter dem Finger, mit großzügiger Trefferfläche.
    private func node(at location: CGPoint, in graph: KnowledgeGraph, center: CGPoint) -> KnowledgeGraph.Node? {
        var best: (node: KnowledgeGraph.Node, distance: CGFloat)?
        for node in graph.nodes {
            guard let point = screenPoint(node.id, center: center) else { continue }
            let distance = hypot(point.x - location.x, point.y - location.y)
            if distance < 26, distance < (best?.distance ?? .infinity) {
                best = (node, distance)
            }
        }
        return best?.node
    }

    /// Ein Griff: Auf einem Punkt verschiebt er den Punkt, sonst die ganze Karte.
    /// Ohne Bewegung ist es ein Antippen.
    private func dragGesture(_ graph: KnowledgeGraph, center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if value.translation == .zero {
                    let hit = node(at: value.startLocation, in: graph, center: center)
                    draggedID = hit?.id
                    dragStartPoint = hit.flatMap { positions[$0.id] }
                }
                if let draggedID, let start = dragStartPoint {
                    positions[draggedID] = InkPoint(
                        start.x + Double(value.translation.width / scale),
                        start.y + Double(value.translation.height / scale))
                } else {
                    offset = CGSize(
                        width: settledOffset.width + value.translation.width,
                        height: settledOffset.height + value.translation.height)
                }
            }
            .onEnded { value in
                let moved = hypot(value.translation.width, value.translation.height)
                if moved < 6 {
                    tapped(node(at: value.startLocation, in: graph, center: center))
                }
                if draggedID == nil { settledOffset = offset }
                draggedID = nil
                dragStartPoint = nil
            }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                scale = min(4, max(0.25, settledScale * value.magnification))
            }
            .onEnded { _ in settledScale = scale }
    }

    private func tapped(_ node: KnowledgeGraph.Node?) {
        guard let node else {
            selectedID = nil
            return
        }
        if isLinking {
            guard let start = linkStart else {
                linkStart = node.id
                return
            }
            if start != node.id { study.toggleLink(from: start, to: node.id) }
            linkStart = nil
        } else {
            selectedID = node.id
        }
    }

    private func open(_ node: KnowledgeGraph.Node) {
        switch node.kind {
        case .planet:
            onSelectFolder(node.id)
        case .notebook, .chapter:
            if let id = node.notebookID { onOpenNotebook(id) }
        case .deck:
            openDeck = study.decks.first { $0.id == node.id }
        }
    }
}
