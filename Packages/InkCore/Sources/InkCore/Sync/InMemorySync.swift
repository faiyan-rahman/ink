import Foundation

/// `SyncStore` im Arbeitsspeicher – für Tests und bis der SwiftData-Speicher steht.
public actor InMemorySyncStore<Record: SyncableRecord>: SyncStore {
    private var entries: [UUID: LocalEntry<Record>] = [:]
    private var savedCursor: Date?

    public init() {}

    public func entry(id: UUID) -> LocalEntry<Record>? {
        entries[id]
    }

    public func dirtyEntries() -> [LocalEntry<Record>] {
        entries.values.filter(\.isDirty)
    }

    public func modify(id: UUID, _ change: @Sendable (LocalEntry<Record>?) -> LocalEntry<Record>?) {
        if let updated = change(entries[id]) {
            entries[id] = updated
        }
    }

    public func cursor() -> Date? {
        savedCursor
    }

    public func setCursor(_ date: Date) {
        savedCursor = date
    }

    public func allEntries() -> [LocalEntry<Record>] {
        Array(entries.values)
    }
}

/// Fehler, die `InMemoryRemoteTable` auf Wunsch auslöst.
public enum SimulatedNetworkError: Error, Equatable, Sendable {
    case offline
    case responseLost
}

/// Nachbildung einer Server-Tabelle für Tests. Zählt `version` hoch und
/// setzt `updatedAt` – wie der Trigger `private.set_sync_columns`.
public actor InMemoryRemoteTable<Record: SyncableRecord>: RemoteTable {
    private var rows: [UUID: Record] = [:]
    private var clock: Date
    private let tick: TimeInterval
    private var isOffline = false
    private var responseWillBeLost = false

    /// `tick` = wie weit die Serveruhr pro Schreiben vorrückt (0 = alle gleich).
    public init(startingAt clock: Date = Date(), tick: TimeInterval = 1) {
        self.clock = clock
        self.tick = tick
    }

    // MARK: RemoteTable

    public func fetch(id: UUID) throws -> Record? {
        try checkOnline()
        return rows[id]
    }

    public func insert(_ record: Record) throws -> Record {
        try checkOnline()
        guard rows[record.id] == nil else { throw RemoteTableError.alreadyExists }
        var row = record
        row.version = 1
        row.updatedAt = nextTimestamp()
        rows[row.id] = row
        try deliverResponse()
        return row
    }

    public func update(_ record: Record, expectedVersion: Int64) throws -> Record? {
        try checkOnline()
        guard let existing = rows[record.id], existing.version == expectedVersion else {
            return nil
        }
        var row = record
        row.version = existing.version + 1
        row.updatedAt = nextTimestamp()
        rows[row.id] = row
        try deliverResponse()
        return row
    }

    public func changes(since: Date, limit: Int) throws -> [Record] {
        try checkOnline()
        let sorted = rows.values
            .filter { $0.updatedAt >= since }
            .sorted { ($0.updatedAt, $0.id.lowercasedString) < ($1.updatedAt, $1.id.lowercasedString) }
        return Array(sorted.prefix(limit))
    }

    // MARK: Test-Hilfen

    public func row(id: UUID) -> Record? {
        rows[id]
    }

    /// Ein anderes Gerät schreibt diese Zeile.
    public func simulateOtherDevice(_ record: Record) {
        var row = record
        row.version = (rows[record.id]?.version ?? 0) + 1
        row.updatedAt = nextTimestamp()
        rows[row.id] = row
    }

    public func setOffline(_ offline: Bool) {
        isOffline = offline
    }

    /// Das nächste Schreiben klappt, aber die Antwort kommt nie an.
    public func loseNextResponse() {
        responseWillBeLost = true
    }

    // MARK: Intern

    private func checkOnline() throws {
        if isOffline { throw SimulatedNetworkError.offline }
    }

    private func deliverResponse() throws {
        if responseWillBeLost {
            responseWillBeLost = false
            throw SimulatedNetworkError.responseLost
        }
    }

    private func nextTimestamp() -> Date {
        clock = clock.addingTimeInterval(tick)
        return clock
    }
}
