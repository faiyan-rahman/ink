import Foundation

/// Was die Sync-Engine mit einer lokalen Änderung tun soll.
public enum SyncDecision<Record: SyncableRecord>: Hashable, Sendable {
    /// Hochladen. `expectedVersion` ist die Version, die auf dem Server stehen
    /// muss (`update … where version = expectedVersion`); `nil` = neu anlegen.
    case push(Record, expectedVersion: Int64?)
    /// Server-Stand gewinnt – lokal übernehmen, lokale Änderung verwerfen.
    case acceptServer(Record)
    /// Beide Seiten sind gleich, nichts zu tun.
    case upToDate
}

/// Last-Writer-Wins pro Zeile (bei Seiten: pro Seite).
///
/// Ablauf beim Hochladen einer lokalen Änderung:
/// 1. Steht auf dem Server noch die Version, auf der wir aufgebaut haben?
///    → kein Konflikt, einfach hochladen ("fast-forward").
/// 2. Sonst hat ein anderes Gerät zwischendurch geschrieben → Konflikt.
///    Gewinner ist, wer **auf dem Gerät** später geändert hat
///    (`clientUpdatedAt`). Bei Gleichstand gewinnt der Server – so entscheiden
///    alle Geräte gleich, egal wer zuerst fragt.
///
/// Bekannte Grenze: Geht die Uhr eines Geräts falsch, gewinnt es zu oft oder
/// zu selten. Für zwei Personen mit eigenen Daten ist das okay; später ließe
/// sich das mit einer Hybrid Logical Clock verbessern.
public enum LastWriterWins {

    public static func decide<R: SyncableRecord>(local: R, server: R?) -> SyncDecision<R> {
        guard let server else {
            // Zeile existiert auf dem Server (noch) nicht.
            return .push(local, expectedVersion: nil)
        }
        precondition(local.id == server.id, "Vergleich verschiedener Zeilen")

        if contentEquals(local, server) {
            return .upToDate
        }
        if local.version == server.version {
            // Niemand sonst hat geschrieben → fast-forward.
            return .push(local, expectedVersion: server.version)
        }
        if local.clientUpdatedAt > server.clientUpdatedAt {
            // Konflikt, lokal ist neuer → auf aktuellen Serverstand "rebasen".
            var rebased = local
            rebased.version = server.version
            return .push(rebased, expectedVersion: server.version)
        }
        return .acceptServer(server)
    }

    /// Wählt aus zwei Ständen derselben Zeile den Gewinner (z. B. wenn ein
    /// Realtime-Update eintrifft, während lokal noch etwas in der Queue liegt).
    public static func winner<R: SyncableRecord>(_ a: R, _ b: R) -> R {
        if a.clientUpdatedAt != b.clientUpdatedAt {
            return a.clientUpdatedAt > b.clientUpdatedAt ? a : b
        }
        return a.version >= b.version ? a : b
    }

    /// Gleich bis auf die Felder, die nur der Server pflegt?
    static func contentEquals<R: SyncableRecord>(_ a: R, _ b: R) -> Bool {
        var a = a
        a.version = b.version
        a.updatedAt = b.updatedAt
        return a == b
    }
}
