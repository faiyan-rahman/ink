import Foundation
import InkCore
import Supabase

/// Darf dieses Konto Sammelstücke für alle veröffentlichen?
/// Nur eine Anzeige-Frage: Die Datenbank prüft es beim Schreiben selbst noch einmal.
public enum AppAdmin {
    private struct Row: Decodable {
        let user_id: UUID
    }

    public static func isAdmin(_ userID: UUID, backend: Backend) async -> Bool {
        let rows: [Row]? = try? await backend.client
            .from("app_admins")
            .select("user_id")
            .eq("user_id", value: userID.lowercasedString)
            .limit(1)
            .execute()
            .value
        return !(rows ?? []).isEmpty
    }
}
