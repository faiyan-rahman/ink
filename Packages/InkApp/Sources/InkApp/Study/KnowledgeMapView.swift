import InkCore
import SwiftUI

/// Wissenskarte: Planeten, Notizbücher, Kapitel und Stapel als Netz.
/// Die Bibliothek ergibt die festen Verbindungen, eigene zieht man im Verbinden-Modus.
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
    @State private var isLinking = false
    @State private var linkStart: UUID?
    @State private var openDeck: Deck?

    private var study: StudyModel { model.study }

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
                Color(uiColor: .systemGroupedBackground)
                    .contentShape(Rectangle())
                    .gesture(panGesture)
                    .simultaneousGesture(zoomGesture)
                if let graph {
                    if graph.nodes.isEmpty {
                        ContentUnavailableView(
                            "Noch nichts zu sehen",
                            systemImage: "point.3.connected.trianglepath.dotted",
                            description: Text("Lege Notizbücher, Kapitel oder Kartenstapel an."))
                    } else {
                        edges(graph, center: center)
                        ForEach(graph.nodes) { node in
                            if let point = screenPoint(node.id, center: center) {
                                nodeView(node)
                                    .position(point)
                            }
                        }
                    }
                } else {
                    ProgressView("Karte wird angeordnet …")
                }
            }
        }
        .clipped()
        .navigationTitle("Wissenskarte")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: $isLinking) {
                    Label("Verbinden", systemImage: "link")
                }
                .toggleStyle(.button)
            }
        }
        .overlay(alignment: .bottom) {
            if isLinking {
                Text(linkStart == nil ? "Tippe auf den ersten Punkt" : "Tippe auf den zweiten Punkt. Dieselbe Verbindung noch einmal entfernt sie.")
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .esroGlass(in: Capsule())
                    .padding(.bottom, 20)
            }
        }
        .onChange(of: isLinking) { _, _ in linkStart = nil }
        .task(id: signature) {
            await arrange()
        }
        .sheet(item: $openDeck) { deck in
            DeckDetailSheet(model: model, deck: deck)
        }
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
        withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { positions = result }
    }

    private func screenPoint(_ id: UUID, center: CGPoint) -> CGPoint? {
        guard let point = positions[id] else { return nil }
        return CGPoint(
            x: center.x + offset.width + CGFloat(point.x) * scale,
            y: center.y + offset.height + CGFloat(point.y) * scale)
    }

    private struct Line {
        let from: CGPoint
        let to: CGPoint
        let isManual: Bool
    }

    private func edges(_ graph: KnowledgeGraph, center: CGPoint) -> some View {
        let lines = graph.edges.compactMap { edge -> Line? in
            guard let from = screenPoint(edge.from, center: center),
                  let to = screenPoint(edge.to, center: center)
            else { return nil }
            return Line(from: from, to: to, isManual: edge.isManual)
        }
        let manual = Esro.indigo
        let automatic = Color.secondary.opacity(0.4)
        return Canvas { context, _ in
            for line in lines {
                var path = Path()
                path.move(to: line.from)
                path.addLine(to: line.to)
                context.stroke(
                    path,
                    with: .color(line.isManual ? manual : automatic),
                    style: StrokeStyle(lineWidth: line.isManual ? 2 : 1, dash: line.isManual ? [] : [4, 4]))
            }
        }
        .allowsHitTesting(false)
    }

    private func nodeView(_ node: KnowledgeGraph.Node) -> some View {
        Button {
            tapped(node)
        } label: {
            VStack(spacing: 4) {
                nodeIcon(node)
                Text(node.title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .frame(maxWidth: 110)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.thinMaterial, in: Capsule())
            }
            .overlay {
                if linkStart == node.id {
                    Circle()
                        .stroke(Esro.indigo, lineWidth: 2)
                        .frame(width: 60, height: 60)
                        .offset(y: -10)
                }
            }
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(.primary)
    }

    @ViewBuilder
    private func nodeIcon(_ node: KnowledgeGraph.Node) -> some View {
        switch node.kind {
        case .planet:
            if let folder = model.folder(node.id) {
                PlanetView(look: PlanetLook.of(folder), animated: false)
                    .frame(width: 46, height: 46)
            }
        case .notebook:
            icon("book.closed.fill", color: Esro.indigo, size: 40)
        case .chapter:
            icon("bookmark.fill", color: .teal, size: 30)
        case .deck:
            icon("rectangle.on.rectangle.fill", color: Esro.visor, size: 36)
        }
    }

    private func icon(_ systemName: String, color: Color, size: CGFloat) -> some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.45))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .shadow(color: color.opacity(0.4), radius: 6, y: 2)
    }

    private func tapped(_ node: KnowledgeGraph.Node) {
        if isLinking {
            guard let start = linkStart else {
                linkStart = node.id
                return
            }
            if start != node.id { study.toggleLink(from: start, to: node.id) }
            linkStart = nil
            return
        }
        switch node.kind {
        case .planet:
            onSelectFolder(node.id)
        case .notebook, .chapter:
            if let id = node.notebookID { onOpenNotebook(id) }
        case .deck:
            openDeck = study.decks.first { $0.id == node.id }
        }
    }

    private var panGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                offset = CGSize(
                    width: settledOffset.width + value.translation.width,
                    height: settledOffset.height + value.translation.height)
            }
            .onEnded { _ in settledOffset = offset }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                scale = min(4, max(0.25, settledScale * value.magnification))
            }
            .onEnded { _ in settledScale = scale }
    }
}
