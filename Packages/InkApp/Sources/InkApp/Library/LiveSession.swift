import InkCore
import InkSync
import SwiftUI
import UIKit

/// Die Live-Verbindung dieses Geräts: Wer ist noch online, wo ist er, was schreibt er?
@MainActor
@Observable
final class LiveSession {
    private(set) var peers = LivePeers()
    /// Diesem Gerät wird gerade gefolgt.
    private(set) var followedID: UUID?

    private let channel: LiveChannel
    private let deviceID: UUID
    private let deviceName = UIDevice.current.localizedModel
    @ObservationIgnored private var position: LivePosition
    @ObservationIgnored private var heartbeat: Task<Void, Never>?
    @ObservationIgnored private var lastWrite: Date?
    @ObservationIgnored private var isConnected = false
    @ObservationIgnored private var isConnecting = false

    @ObservationIgnored var onNeedsSync: (@MainActor () -> Void)?
    @ObservationIgnored var onRemoteDelta: (@MainActor (UUID, PageDelta) -> Void)?
    @ObservationIgnored var onRemoteStroke: (@MainActor (UUID, Stroke) -> Void)?

    private static let deviceKey = "esro.live.deviceID"

    init(backend: Backend, userID: UUID) {
        channel = LiveChannel(backend: backend, userID: userID)
        if let stored = UserDefaults.standard.string(forKey: Self.deviceKey), let id = UUID(uuidString: stored) {
            deviceID = id
        } else {
            let id = UUID()
            UserDefaults.standard.set(id.uuidString, forKey: Self.deviceKey)
            deviceID = id
        }
        position = LivePosition(deviceName: deviceName)
    }

    var hasPeers: Bool { !peers.peers.isEmpty }

    /// Wo das Gerät gerade ist, dem gefolgt wird.
    var followedPosition: LivePosition? {
        peers.peers.first { $0.id == followedID }?.position
    }

    func follow(_ id: UUID?) {
        followedID = id
    }

    // MARK: Verbindung

    func resume() {
        guard !isConnected, !isConnecting else { return }
        isConnecting = true
        Task {
            do {
                try await channel.connect { [weak self] message in
                    await self?.received(message)
                }
                isConnected = true
                send(.hello(currentPosition()))
                startHeartbeat()
            } catch {
                isConnected = false // beim nächsten Wechsel in den Vordergrund erneut
            }
            isConnecting = false
        }
    }

    func pause() {
        heartbeat?.cancel()
        heartbeat = nil
        let channel = channel, message = LiveMessage(deviceID: deviceID, body: .goodbye)
        isConnected = false
        followedID = nil
        peers = LivePeers()
        Task {
            await channel.send(message)
            await channel.disconnect()
        }
    }

    private func startHeartbeat() {
        heartbeat?.cancel()
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, let self else { return }
                self.send(.position(self.currentPosition()))
                self.peers.removeExpired(at: Date())
                if self.followedPosition == nil { self.followedID = nil }
            }
        }
    }

    private func send(_ body: LiveMessage.Body) {
        guard isConnected else { return }
        let channel = channel, message = LiveMessage(deviceID: deviceID, body: body)
        Task { await channel.send(message) }
    }

    private func currentPosition() -> LivePosition {
        var current = position
        current.isWriting = lastWrite.map { Date().timeIntervalSince($0) < 6 } ?? false
        return current
    }

    // MARK: Senden

    func updatePosition(notebookID: UUID?, pageID: UUID?) {
        guard position.notebookID != notebookID || position.pageID != pageID else { return }
        position.notebookID = notebookID
        position.pageID = pageID
        send(.position(currentPosition()))
    }

    func sendDelta(pageID: UUID, delta: PageDelta) {
        let wasIdle = lastWrite.map { Date().timeIntervalSince($0) >= 6 } ?? true
        lastWrite = Date()
        if wasIdle { send(.position(currentPosition())) }
        guard hasPeers else { return }
        // Zu groß für eine Nachricht: Der Abgleich bringt es ohnehin nach.
        if let size = try? JSONEncoder().encode(delta).count, size > LiveMessage.maxBytes - 1000 { return }
        send(.pageDelta(pageID: pageID, delta: delta))
    }

    func sendLiveStroke(pageID: UUID, stroke: Stroke) {
        guard hasPeers else { return }
        send(.liveStroke(pageID: pageID, data: InkCodec.encode([stroke])))
    }

    /// Etwas liegt jetzt auf dem Server.
    func sendChanged() {
        guard hasPeers else { return }
        send(.changed)
    }

    // MARK: Empfangen

    private func received(_ message: LiveMessage) {
        guard message.deviceID != deviceID else { return }
        let now = Date()
        switch message.body {
        case .hello(let position):
            peers.update(message.deviceID, position: position, at: now)
            send(.position(currentPosition())) // damit der Neue uns gleich sieht
        case .position(let position):
            peers.update(message.deviceID, position: position, at: now)
        case .pageDelta(let pageID, let delta):
            onRemoteDelta?(pageID, delta)
        case .liveStroke(let pageID, let data):
            if let stroke = (try? InkCodec.decode(data))?.first {
                onRemoteStroke?(pageID, stroke)
            }
        case .changed:
            onNeedsSync?()
        case .goodbye:
            peers.remove(message.deviceID)
            if followedID == message.deviceID { followedID = nil }
        }
    }
}

/// Knopf in der oberen Leiste: zeigt andere Geräte und schaltet das Folgen.
struct LiveButton: View {
    let model: LibraryModel

    @State private var showDetails = false

    var body: some View {
        Button {
            showDetails = true
        } label: {
            Image(systemName: model.live.followedID == nil ? "dot.radiowaves.left.and.right" : "eye.fill")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Esro.indigo)
                .frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Andere Geräte")
        .popover(isPresented: $showDetails) {
            LivePeerList(model: model)
                .padding(16)
                .frame(minWidth: 300)
        }
    }
}

struct LivePeerList: View {
    let model: LibraryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: "GERÄTE ONLINE")
            ForEach(model.live.peers.peers) { peer in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(peer.position.deviceName).font(.headline)
                        Text(model.describe(peer.position))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    followButton(peer)
                }
            }
        }
    }

    private func followButton(_ peer: LivePeers.Peer) -> some View {
        let isFollowing = model.live.followedID == peer.id
        return Button(isFollowing ? "Nicht mehr folgen" : "Folgen") {
            model.live.follow(isFollowing ? nil : peer.id)
        }
        .buttonStyle(.bordered)
        .tint(Esro.indigo)
        .disabled(peer.position.notebookID == nil && !isFollowing)
    }
}

/// Hinweis in der Bibliothek: „iPad schreibt in Mathe“.
struct LiveBanner: View {
    let model: LibraryModel

    var body: some View {
        if let peer = model.live.peers.peers.first(where: { $0.position.notebookID != nil }) {
            HStack(spacing: 12) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .foregroundStyle(Esro.indigo)
                VStack(alignment: .leading, spacing: 1) {
                    Text(peer.position.deviceName).font(.subheadline.weight(.semibold))
                    Text(model.describe(peer.position)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Button("Folgen") { model.live.follow(peer.id) }
                    .buttonStyle(.borderedProminent)
                    .tint(Esro.indigo)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .esroGlass(in: Capsule())
            .padding(.bottom, 20)
        }
    }
}
