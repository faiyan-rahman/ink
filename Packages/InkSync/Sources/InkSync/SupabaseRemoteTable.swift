import Foundation
import InkCore
import Supabase

/// `RemoteTable` (Protokoll aus InkCore) auf einer Supabase-Tabelle.
/// RLS sorgt dafür, dass nur die eigenen Zeilen sichtbar sind.
public struct SupabaseRemoteTable<Record: SyncableRecord>: RemoteTable {
    private let backend: Backend

    public init(backend: Backend) {
        self.backend = backend
    }

    public func fetch(id: UUID) async throws -> Record? {
        let rows: [Record] = try await backend.client
            .from(Record.tableName)
            .select()
            .eq("id", value: id.lowercasedString)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    public func insert(_ record: Record) async throws -> Record {
        do {
            let row: Record = try await backend.client
                .from(Record.tableName)
                .insert(record)
                .select()
                .single()
                .execute()
                .value
            return row
        } catch let error as PostgrestError where error.code == "23505" {
            // 23505 = unique_violation: Zeile mit dieser id gibt es schon.
            throw RemoteTableError.alreadyExists
        }
    }

    public func update(_ record: Record, expectedVersion: Int64) async throws -> Record? {
        // Optimistisches Sperren: nur schreiben, wenn noch die erwartete
        // Version auf dem Server steht. Sonst kommt eine leere Liste zurück.
        let rows: [Record] = try await backend.client
            .from(Record.tableName)
            .update(record)
            .eq("id", value: record.id.lowercasedString)
            .eq("version", value: String(expectedVersion))
            .select()
            .execute()
            .value
        return rows.first
    }

    public func changes(since: Date, limit: Int) async throws -> [Record] {
        let rows: [Record] = try await backend.client
            .from(Record.tableName)
            .select()
            .gte("updated_at", value: Self.timestamp(since))
            .order("updated_at", ascending: true)
            .order("id", ascending: true)
            .limit(limit)
            .execute()
            .value
        return rows
    }

    /// Zeitstempel im Format, das Postgres versteht (mit Millisekunden).
    static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
