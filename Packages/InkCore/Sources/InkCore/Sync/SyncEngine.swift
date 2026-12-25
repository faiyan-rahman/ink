import Foundation

// Sync-Engine: bringt lokalen Speicher und Server zusammen.
//
// Ablauf (siehe docs/BACKEND.md):
// - Push: Jede lokale Änderung ("dirty") wird hochgeladen.
//   Neu (version 0) → insert. Sonst → update … where version = erwartet.
//   0 Zeilen getroffen = jemand anderes war schneller → Serverstand holen,
//   LastWriterWins.decide entscheidet.
// - Pull: Alles holen, was sich seit dem letzten Mal geändert hat
//   (Cursor = neuestes updated_at), und lokal übernehmen.
//
// Die Engine kennt weder Supabase noch SwiftData – nur die zwei Protokolle
// unten. Deshalb lässt sie sich unter Linux testen.

/// Ein Datensatz im lokalen Speicher plus "muss noch hoch?".
public struct LocalEntry<Record: SyncableRecord>: Hashable, Sendable {
    public var record: Record
    /// true = lokale Änderung, die der Server noch nicht hat.
    public var isDirty: Bool

    public init(record: Record, isDirty: Bool) {
        self.record = record
        self.isDirty = isDirty
    }
}

/// Lokaler Speicher für EINE Tabelle (später SwiftData, in Tests im Speicher).
public protocol SyncStore<Record>: Sendable {
    associatedtype Record: SyncableRecord

    func entry(id: UUID) async throws -> LocalEntry<Record>?
    func dirtyEntries() async throws -> [LocalEntry<Record>]
    /// Lesen und Schreiben in einem Schritt, ohne dass etwas dazwischenkommt.
    /// `nil` zurückgeben heißt: nichts speichern.
    func modify(id: UUID, _ change: @Sendable (LocalEntry<Record>?) -> LocalEntry<Record>?) async throws
    /// Neuestes `updated_at`, das wir vom Server gesehen haben.
    func cursor() async throws -> Date?
    func setCursor(_ date: Date) async throws
}

extension SyncStore {
    /// Benutzeränderung speichern (vorher `touch()` aufrufen!).
    /// `version`/`updatedAt` bleiben wie im Speicher – die pflegt nur der Sync.
    public func saveLocal(_ record: Record) async throws {
        try await modify(id: record.id) { current in
            var updated = record
            if let current {
                updated.version = current.record.version
                updated.updatedAt = current.record.updatedAt
            }
            return LocalEntry(record: updated, isDirty: true)
        }
    }
}

/// Eine Tabelle auf dem Server (später Supabase, in Tests im Speicher).
public protocol RemoteTable<Record>: Sendable {
    associatedtype Record: SyncableRecord

    func fetch(id: UUID) async throws -> Record?
    /// Wirft `RemoteTableError.alreadyExists`, wenn die id schon existiert.
    func insert(_ record: Record) async throws -> Record
    /// `update … where id = … and version = expectedVersion`.
    /// `nil` = keine Zeile getroffen (Konflikt oder Zeile weg).
    func update(_ record: Record, expectedVersion: Int64) async throws -> Record?
    /// Zeilen mit `updated_at >= since`, sortiert nach (updated_at, id).
    func changes(since: Date, limit: Int) async throws -> [Record]
}

public enum RemoteTableError: Error, Equatable, Sendable {
    /// Insert, aber die Zeile gibt es schon (z. B. ging die erste Antwort verloren).
    case alreadyExists
}

public enum SyncError: Error, Equatable, Sendable {
    /// Auch nach mehreren Versuchen schreibt jemand anderes dazwischen.
    case tooManyConflicts(UUID)
}

/// Was ein Sync-Durchlauf getan hat.
public struct SyncReport: Hashable, Sendable {
    public var pushed = 0
    public var serverWon = 0
    public var alreadyUpToDate = 0
    public var received = 0
    /// Fehler pro Datensatz. Der Datensatz bleibt "dirty" und wird beim
    /// nächsten Mal wieder versucht.
    public var failures: [UUID: String] = [:]

    public init() {}
}

/// Sync für EINE Tabelle.
public actor SyncEngine<Record: SyncableRecord> {
    private let store: any SyncStore<Record>
    private let remote: any RemoteTable<Record>
    private let pageSize: Int
    /// Postgres setzt `updated_at = now()` = Beginn der Transaktion. Eine lange
    /// Transaktion kann also NACH unserem Pull mit einem ÄLTEREN Zeitstempel
    /// sichtbar werden. Deshalb fragen wir immer ein Stück zurück; doppelt
    /// empfangene Zeilen schaden nicht.
    private let overlap: TimeInterval

    public init(
        store: any SyncStore<Record>,
        remote: any RemoteTable<Record>,
        pageSize: Int = 500,
        overlap: TimeInterval = 300
    ) {
        self.store = store
        self.remote = remote
        self.pageSize = max(1, pageSize)
        self.overlap = overlap
    }

    /// Erst hochladen, dann holen.
    public func sync() async throws -> SyncReport {
        var report = try await push()
        report.received = try await pull()
        return report
    }

    // MARK: Push

    public func push() async throws -> SyncReport {
        var report = SyncReport()
        // Älteste zuerst: Eltern (Ordner, Notizbuch) entstehen meist vor
        // ihren Kindern – so passen die Fremdschlüssel auf dem Server.
        let dirty = try await store.dirtyEntries()
            .map(\.record)
            .sorted { $0.createdAt < $1.createdAt }

        for local in dirty {
            do {
                switch try await pushOne(local) {
                case .pushed: report.pushed += 1
                case .serverWon: report.serverWon += 1
                case .upToDate: report.alreadyUpToDate += 1
                }
            } catch {
                report.failures[local.id] = String(describing: error)
            }
        }
        return report
    }

    private enum PushOutcome {
        case pushed, serverWon, upToDate
    }

    private func pushOne(_ local: Record) async throws -> PushOutcome {
        var candidate = local
        for _ in 0..<3 {
            var result: Record? = nil
            if candidate.version == 0 {
                do {
                    result = try await remote.insert(candidate)
                } catch RemoteTableError.alreadyExists {
                    result = nil
                }
            } else {
                result = try await remote.update(candidate, expectedVersion: candidate.version)
            }

            if let server = result {
                try await reconcile(pushedStamp: local.clientUpdatedAt, server: server)
                return .pushed
            }

            // Konflikt: aktuellen Serverstand holen und entscheiden.
            let server = try await remote.fetch(id: local.id)
            switch LastWriterWins.decide(local: candidate, server: server) {
            case .push(let rebased, let expectedVersion):
                candidate = rebased
                if expectedVersion == nil { candidate.version = 0 } // Zeile weg → neu anlegen
            case .acceptServer(let winner):
                try await reconcile(pushedStamp: local.clientUpdatedAt, server: winner)
                return .serverWon
            case .upToDate:
                if let server {
                    try await reconcile(pushedStamp: local.clientUpdatedAt, server: server)
                }
                return .upToDate
            }
        }
        throw SyncError.tooManyConflicts(local.id)
    }

    private func reconcile(pushedStamp: Date, server: Record) async throws {
        try await store.modify(id: server.id) { current in
            Self.afterPush(current: current, pushedStamp: pushedStamp, server: server)
        }
    }

    /// Nach dem Upload: Serverstand übernehmen – außer der Benutzer hat
    /// WÄHREND des Uploads weiter geändert. Dann seine Änderung behalten,
    /// nur auf die neue Serverversion setzen, und beim nächsten Push hoch damit.
    static func afterPush(current: LocalEntry<Record>?, pushedStamp: Date, server: Record) -> LocalEntry<Record> {
        guard let current, current.isDirty, current.record.clientUpdatedAt != pushedStamp else {
            return LocalEntry(record: server, isDirty: false)
        }
        var rebased = current.record
        rebased.version = server.version
        rebased.updatedAt = server.updatedAt
        return LocalEntry(record: rebased, isDirty: true)
    }

    // MARK: Pull

    /// Holt alle Änderungen seit dem Cursor. Gibt die Anzahl empfangener
    /// Zeilen zurück (inklusive doppelter aus dem Überlappungsfenster).
    @discardableResult
    public func pull() async throws -> Int {
        let saved = try await store.cursor()
        var since = saved.map { $0.addingTimeInterval(-overlap) } ?? .distantPast
        var limit = pageSize
        var newest = saved
        var received = 0

        while true {
            let page = try await remote.changes(since: since, limit: limit)
            for server in page {
                try await store.modify(id: server.id) { current in
                    Self.afterPull(current: current, server: server)
                }
                newest = max(newest ?? server.updatedAt, server.updatedAt)
            }
            received += page.count

            guard page.count >= limit, let last = page.last else { break }
            // Nächste Seite ab der letzten Zeile (1 ms zurück wegen Rundung).
            let next = last.updatedAt.addingTimeInterval(-0.001)
            if next > since {
                since = next
            } else {
                // Ganze Seite mit demselben Zeitstempel → größere Seite holen.
                limit *= 2
            }
        }

        if let newest, newest != saved {
            try await store.setCursor(newest)
        }
        return received
    }

    /// Eine Zeile vom Server lokal übernehmen?
    static func afterPull(current: LocalEntry<Record>?, server: Record) -> LocalEntry<Record>? {
        guard let current else {
            return LocalEntry(record: server, isDirty: false)
        }
        if current.isDirty {
            // Lokale Änderung, die noch nicht oben ist: gleiche Regel wie
            // LastWriterWins (Gleichstand → Server gewinnt).
            if server.clientUpdatedAt >= current.record.clientUpdatedAt {
                return LocalEntry(record: server, isDirty: false)
            }
            return current // lokal neuer – der nächste Push klärt das
        }
        // Nie eine neuere lokale Version durch eine ältere ersetzen.
        return server.version >= current.record.version
            ? LocalEntry(record: server, isDirty: false)
            : current
    }
}
