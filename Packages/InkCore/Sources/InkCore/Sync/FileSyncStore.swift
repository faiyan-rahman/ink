import Foundation

/// `SyncStore`, der seinen Stand als JSON-Datei speichert: überlebt
/// App-Neustarts und funktioniert offline.
///
/// Warum keine Datenbank? Für Metadaten (Ordner, Notizbücher, Seiten) sind
/// das höchstens ein paar tausend Zeilen – eine Datei pro Tabelle reicht,
/// ist leicht zu verstehen und läuft auch unter Linux (Tests!).
/// Zeichnungen und PDFs liegen ohnehin getrennt in Storage.
/// Später ließe sich das Schreiben bündeln, falls es bei vielen Zeilen bremst.
public actor FileSyncStore<Record: SyncableRecord>: SyncStore {
    private struct StoredEntry: Codable {
        var record: Record
        var isDirty: Bool
    }

    private struct Snapshot: Codable {
        var entries: [StoredEntry]
        var cursor: Date?
    }

    public let fileURL: URL
    private var entries: [UUID: LocalEntry<Record>] = [:]
    private var savedCursor: Date?
    private var observers: [UUID: AsyncStream<[LocalEntry<Record>]>.Continuation] = [:]

    /// Lädt die Datei, falls vorhanden. Ist sie kaputt, beginnt der Speicher
    /// leer – der nächste Sync holt alles wieder vom Server.
    public init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) {
            for stored in snapshot.entries {
                entries[stored.record.id] = LocalEntry(record: stored.record, isDirty: stored.isDirty)
            }
            savedCursor = snapshot.cursor
        }
    }

    // MARK: SyncStore

    public func entry(id: UUID) -> LocalEntry<Record>? {
        entries[id]
    }

    public func dirtyEntries() -> [LocalEntry<Record>] {
        entries.values.filter(\.isDirty)
    }

    public func modify(id: UUID, _ change: @Sendable (LocalEntry<Record>?) -> LocalEntry<Record>?) throws {
        guard let updated = change(entries[id]) else { return }
        if updated == entries[id] { return } // nichts geändert → nicht schreiben
        entries[id] = updated
        try persist()
    }

    public func cursor() -> Date? {
        savedCursor
    }

    public func setCursor(_ date: Date) throws {
        savedCursor = date
        try persist()
    }

    // MARK: Zusätzlich

    /// Viele Datensätze auf einmal, zum Beispiel alle Seiten einer PDF.
    /// Schreibt die Datei nur einmal statt einmal pro Datensatz.
    public func saveLocal(all records: [Record]) throws {
        for record in records {
            var updated = record
            if let current = entries[record.id]?.record {
                updated.version = current.version
                updated.updatedAt = current.updatedAt
            }
            entries[record.id] = LocalEntry(record: updated, isDirty: true)
        }
        try persist()
    }

    public func allEntries() -> [LocalEntry<Record>] {
        Array(entries.values)
    }

    /// Alles lokal vergessen (z. B. beim Abmelden). Der Server bleibt unberührt.
    public func removeAll() throws {
        entries = [:]
        savedCursor = nil
        try persist()
    }

    /// Liefert sofort den aktuellen Stand und danach bei jeder Änderung den
    /// neuen – egal ob sie vom Benutzer oder vom Sync kommt.
    public nonisolated func observe() -> AsyncStream<[LocalEntry<Record>]> {
        let (stream, continuation) = AsyncStream<[LocalEntry<Record>]>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let token = UUID()
        Task { await self.addObserver(continuation, token: token) }
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            Task { await self.removeObserver(token) }
        }
        return stream
    }

    // MARK: Intern

    private func addObserver(_ continuation: AsyncStream<[LocalEntry<Record>]>.Continuation, token: UUID) {
        observers[token] = continuation
        continuation.yield(Array(entries.values))
    }

    private func removeObserver(_ token: UUID) {
        observers[token] = nil
    }

    private func persist() throws {
        let snapshot = Snapshot(
            entries: entries.values.map { StoredEntry(record: $0.record, isDirty: $0.isDirty) },
            cursor: savedCursor
        )
        let data = try JSONEncoder().encode(snapshot)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        // .atomic: erst in eine Hilfsdatei schreiben, dann umbenennen – so ist
        // die Datei nie halb geschrieben, auch wenn die App mittendrin stirbt.
        try data.write(to: fileURL, options: .atomic)

        let all = Array(entries.values)
        for continuation in observers.values { continuation.yield(all) }
    }
}
