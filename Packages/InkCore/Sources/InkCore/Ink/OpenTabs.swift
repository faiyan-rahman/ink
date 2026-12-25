import Foundation

/// Die offenen Notizbücher in der oberen Leiste, in Reihenfolge.
public struct OpenTabs: Codable, Equatable, Sendable {
    public static let limit = 8

    public private(set) var ids: [UUID]

    public init(ids: [UUID] = []) {
        self.ids = ids
    }

    /// Tab öffnen. Ist kein Platz mehr, geht der älteste – nie der gerade geöffnete.
    public mutating func open(_ id: UUID) {
        guard !ids.contains(id) else { return }
        ids.append(id)
        if ids.count > Self.limit { ids.removeFirst() }
    }

    /// Tab schließen. Ergebnis: der Nachbar, zu dem man wechseln kann (`nil` = keiner mehr).
    @discardableResult
    public mutating func close(_ id: UUID) -> UUID? {
        guard let index = ids.firstIndex(of: id) else { return ids.last }
        ids.remove(at: index)
        return ids.isEmpty ? nil : ids[min(index, ids.count - 1)]
    }

    /// Tabs gelöschter Notizbücher entfernen.
    public mutating func keep(only valid: Set<UUID>) {
        ids.removeAll { !valid.contains($0) }
    }
}
