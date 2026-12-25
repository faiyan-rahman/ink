import Foundation
import InkCore
import Supabase

/// `BlobStore` (Protokoll aus InkCore) auf Supabase Storage.
///
/// Noch ohne lokalen Cache – der kommt mit der Offline-Queue. Für den
/// Smoke-Test reicht das: Er beweist, dass Login, Storage-RLS und
/// kleingeschriebene Pfade zusammenpassen.
public struct SupabaseBlobStore: BlobStore {
    private let backend: Backend

    public init(backend: Backend) {
        self.backend = backend
    }

    public func data(at path: StoragePath) async throws -> Data? {
        do {
            return try await backend.client.storage
                .from(path.bucket.rawValue)
                .download(path: path.path)
        } catch let error as StorageError where error.statusCode == "404" || error.message.contains("not found") {
            return nil
        }
    }

    public func put(_ data: Data, at path: StoragePath) async throws {
        _ = try await backend.client.storage
            .from(path.bucket.rawValue)
            .upload(
                path.path,
                data: data,
                options: FileOptions(
                    cacheControl: "0",               // Zeichnungen ändern sich ständig
                    contentType: Self.contentType(for: path),
                    upsert: true                      // überschreiben statt Fehler
                )
            )
    }

    /// Die Buckets für Bilder und PDFs nehmen nur ihre echten Dateitypen an.
    private static func contentType(for path: StoragePath) -> String {
        if path.path.hasSuffix(".png") { return "image/png" }
        if path.path.hasSuffix(".jpg") { return "image/jpeg" }
        if path.path.hasSuffix(".pdf") { return "application/pdf" }
        return "application/octet-stream"
    }

    public func remove(at path: StoragePath) async throws {
        _ = try await backend.client.storage
            .from(path.bucket.rawValue)
            .remove(paths: [path.path])
    }
}
