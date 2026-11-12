import Foundation

/// Gemeinsame Form aller synchronisierten Zeilen (eine Tabelle in Supabase,
/// ein Modell in Swift). Die Spalten entsprechen der Migration
/// `supabase/migrations/20261112120000_initial_schema.sql`.
///
/// - `version` und `updatedAt` setzt der **Server** (Trigger). Lokal merken wir
///   uns damit, auf welchem Serverstand eine Änderung basiert.
/// - `clientUpdatedAt` setzt das **Gerät**, wenn der Benutzer etwas ändert.
///   Damit entscheidet Last-Writer-Wins bei Konflikten.
/// - `deletedAt` ist der Soft-Delete. Gelöschte Zeilen bleiben bestehen, damit
///   andere Geräte die Löschung mitbekommen.
public protocol SyncableRecord: Identifiable, Codable, Hashable, Sendable where ID == UUID {
    /// Name der Postgres-Tabelle.
    static var tableName: String { get }

    var id: UUID { get }
    var ownerID: UUID { get }
    var createdAt: Date { get }
    var updatedAt: Date { get set }
    var clientUpdatedAt: Date { get set }
    var version: Int64 { get set }
    var deletedAt: Date? { get set }
}

extension SyncableRecord {
    public var isDeleted: Bool { deletedAt != nil }

    /// Bei jeder Benutzeränderung aufrufen (nicht bei Änderungen, die vom
    /// Server kommen!), damit LWW den richtigen Zeitpunkt vergleicht.
    public mutating func touch(at date: Date = Date()) {
        clientUpdatedAt = date
    }

    /// In den Papierkorb legen. Eine Löschung ist für den Sync auch nur eine
    /// Änderung: Sie bekommt einen Zeitstempel und kann per LWW gewinnen
    /// oder verlieren.
    public mutating func softDelete(at date: Date = Date()) {
        deletedAt = date
        clientUpdatedAt = date
    }

    public mutating func restore(at date: Date = Date()) {
        deletedAt = nil
        clientUpdatedAt = date
    }
}
