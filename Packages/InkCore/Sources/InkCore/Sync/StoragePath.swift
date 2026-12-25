import Foundation

/// Storage-Buckets (siehe Migration, Abschnitt 5).
public enum StorageBucket: String, Sendable, CaseIterable {
    case drawings, pdfs, fonts, images
}

/// Ein Pfad in Supabase Storage. Die RLS-Policy verlangt, dass der erste
/// Ordner die User-ID ist – und zwar **kleingeschrieben**, denn Postgres gibt
/// `auth.uid()::text` klein aus, Swift's `uuidString` aber GROSS.
/// Deshalb werden Pfade nur hier gebaut.
public struct StoragePath: Hashable, Sendable, CustomStringConvertible {
    public let bucket: StorageBucket
    public let path: String

    public var description: String { "\(bucket.rawValue)/\(path)" }

    private init(bucket: StorageBucket, ownerID: UUID, file: String) {
        self.bucket = bucket
        self.path = ownerID.lowercasedString + "/" + file
    }

    public static func drawing(ownerID: UUID, pageID: UUID) -> StoragePath {
        StoragePath(bucket: .drawings, ownerID: ownerID, file: pageID.lowercasedString + ".drawing")
    }

    public static func pdf(ownerID: UUID, documentID: UUID) -> StoragePath {
        StoragePath(bucket: .pdfs, ownerID: ownerID, file: documentID.lowercasedString + ".pdf")
    }

    public static func font(ownerID: UUID, fontID: UUID, format: FontAsset.Format) -> StoragePath {
        StoragePath(bucket: .fonts, ownerID: ownerID, file: fontID.lowercasedString + "." + format.rawValue)
    }

    public static func image(ownerID: UUID, imageID: UUID, fileExtension: String) -> StoragePath {
        StoragePath(bucket: .images, ownerID: ownerID,
                    file: imageID.lowercasedString + "." + fileExtension.lowercased())
    }

    /// Die Liste der eigenen Sticker. Liegt bei den Zeichnungen, weil der
    /// Bilder-Bucket nur Bildformate annimmt.
    public static func stickerLibrary(ownerID: UUID) -> StoragePath {
        StoragePath(bucket: .drawings, ownerID: ownerID, file: "sticker-library.json")
    }

    /// Gehört dieser Pfad (laut RLS-Regel) dem Benutzer?
    public static func isOwned(_ path: String, by ownerID: UUID) -> Bool {
        path.hasPrefix(ownerID.lowercasedString + "/")
    }
}

/// Realtime-Topics. Gleiches Thema: Postgres vergleicht UUIDs als Text klein.
public enum RealtimeTopic {
    public static func page(_ pageID: UUID) -> String {
        "page:" + pageID.lowercasedString
    }
}

extension UUID {
    /// So, wie Postgres eine UUID als Text schreibt.
    public var lowercasedString: String { uuidString.lowercased() }
}
