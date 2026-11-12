import Foundation
import Supabase

/// Verbindungsdaten zum Supabase-Projekt.
///
/// Der "publishable key" (früher "anon key") ist absichtlich öffentlich – er
/// steckt in jeder App und erlaubt nur, was RLS erlaubt. Der "secret key"
/// (früher "service_role") darf NIE in die App.
public struct BackendConfig: Sendable, Hashable {
    public var url: URL
    public var publishableKey: String

    public init(url: URL, publishableKey: String) {
        self.url = url
        self.publishableKey = publishableKey
    }

    /// Liest `SupabaseConfig.plist` aus einem Bundle (Schlüssel `SUPABASE_URL`,
    /// `SUPABASE_PUBLISHABLE_KEY`). Die Shells legen die Datei in ihr Bundle,
    /// InkApp hat eine Vorlage in seinen Ressourcen.
    public static func load(from bundle: Bundle, resource: String = "SupabaseConfig") throws -> BackendConfig {
        guard let url = bundle.url(forResource: resource, withExtension: "plist") else {
            throw ConfigError.missingFile(resource + ".plist")
        }
        let data = try Data(contentsOf: url)
        guard
            let dict = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            let urlString = dict["SUPABASE_URL"] as? String,
            let supabaseURL = URL(string: urlString),
            let key = dict["SUPABASE_PUBLISHABLE_KEY"] as? String,
            !key.isEmpty, !key.hasPrefix("REPLACE")
        else {
            throw ConfigError.incomplete
        }
        return BackendConfig(url: supabaseURL, publishableKey: key)
    }

    public enum ConfigError: LocalizedError {
        case missingFile(String)
        case incomplete

        public var errorDescription: String? {
            switch self {
            case .missingFile(let name): "\(name) fehlt im App-Bundle."
            case .incomplete: "SupabaseConfig.plist ist unvollständig (URL oder Key fehlt)."
            }
        }
    }
}

/// Hält den einen `SupabaseClient` der App.
///
/// Warum nur einer? Der Client verwaltet Session, Token-Refresh und die
/// Realtime-Verbindung. Mehrere Instanzen würden sich gegenseitig die
/// Session überschreiben.
public final class Backend: Sendable {
    public let client: SupabaseClient

    public init(config: BackendConfig) {
        client = SupabaseClient(
            supabaseURL: config.url,
            supabaseKey: config.publishableKey,
            options: SupabaseClientOptions(
                auth: .init(
                    // Neues Verhalten: gespeicherte Session sofort melden,
                    // auch wenn das Token gerade abgelaufen ist (Refresh folgt).
                    emitLocalSessionAsInitialSession: true
                )
            )
        )
    }
}
