import Foundation
import InkCore
import Supabase

/// Der private Kanal des Benutzers: Nur seine eigenen Geräte senden und empfangen.
/// Alles, was vom Realtime-Teil von Supabase abhängt, steht hier an einer Stelle.
public actor LiveChannel {
    private static let event = "live"

    private let backend: Backend
    private let topic: String
    private var channel: RealtimeChannelV2?
    private var listener: Task<Void, Never>?

    public init(backend: Backend, userID: UUID) {
        self.backend = backend
        topic = "user:" + userID.lowercasedString
    }

    public func connect(onMessage: @escaping @Sendable (LiveMessage) async -> Void) async throws {
        guard channel == nil else { return }
        let channel = backend.client.channel(topic) { config in
            config.isPrivate = true
            config.broadcast.receiveOwnBroadcasts = false
        }
        let stream = channel.broadcastStream(event: Self.event)
        self.channel = channel
        listener = Task {
            for await message in stream {
                guard let decoded = Self.decode(message) else { continue }
                await onMessage(decoded)
            }
        }
        do {
            try await channel.subscribeWithError()
        } catch {
            await disconnect()
            throw error
        }
    }

    public func disconnect() async {
        listener?.cancel()
        listener = nil
        if let channel {
            await backend.client.removeChannel(channel)
        }
        channel = nil
    }

    /// Ohne Verbindung passiert nichts: Der normale Abgleich holt später alles nach.
    public func send(_ message: LiveMessage) async {
        guard let channel,
              let data = try? JSONEncoder().encode(message),
              data.count <= LiveMessage.maxBytes,
              let text = String(data: data, encoding: .utf8)
        else { return }
        let payload: JSONObject = ["data": .string(text)]
        try? await channel.broadcast(event: Self.event, message: payload)
    }

    /// Je nach Version liegt der Inhalt direkt in der Nachricht oder unter "payload".
    private static func decode(_ message: JSONObject) -> LiveMessage? {
        let text = message["data"]?.stringValue ?? message["payload"]?.objectValue?["data"]?.stringValue
        guard let data = text?.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(LiveMessage.self, from: data)
    }
}
