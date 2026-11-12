import Foundation

/// Nachricht im Realtime-Broadcast-Kanal einer Seite (`page:<uuid>`).
///
/// Es gehen nur **fertige** Striche raus (Stift abgesetzt), nicht jeder Punkt –
/// das spart Nachrichten, und Broadcast-Nachrichten haben ein Größenlimit.
/// Der verlässliche Stand ist immer die gespeicherte Seite in Storage; Deltas
/// sind nur die schnelle Vorschau dazwischen.
public struct StrokeDelta: Codable, Hashable, Sendable {
    public static let event = "stroke"

    public enum Change: Codable, Hashable, Sendable {
        /// Neue Striche als PKDrawing-Daten (nur die neuen Striche).
        case appended(drawingData: Data)
        /// Etwas wurde radiert/verschoben – Empfänger lädt die Seite neu,
        /// sobald die gespeicherte Version > `basedOnVersion` ist.
        case needsReload
    }

    public var pageID: UUID
    /// Damit ein Gerät seine eigenen Nachrichten ignorieren kann.
    public var deviceID: UUID
    /// Pro Gerät und Seite fortlaufend. Lücke → Nachricht verpasst → neu laden.
    public var sequence: Int
    /// Seitenversion, auf der die Striche gezeichnet wurden.
    public var basedOnVersion: Int64
    public var change: Change

    public init(pageID: UUID, deviceID: UUID, sequence: Int, basedOnVersion: Int64, change: Change) {
        self.pageID = pageID
        self.deviceID = deviceID
        self.sequence = sequence
        self.basedOnVersion = basedOnVersion
        self.change = change
    }
}
