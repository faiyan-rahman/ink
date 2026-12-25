import Foundation

/// Wie ein Planet aussieht. Steht in `Folder.icon`, z. B. "planet:gas" oder
/// "planet:gas|color=3F6FB6|ring=1" bei einem selbst gestalteten Planeten.
public struct PlanetSpec: Equatable, Sendable {
    /// Oberfläche, z. B. "gas".
    public var surface: String
    /// Eigene Farbe als RGB (0xRRGGBB). `nil` = Farben der Oberfläche.
    public var color: UInt32?
    /// Eigene Wahl für den Ring. `nil` = wie die Oberfläche.
    public var ring: Bool?

    private static let prefix = "planet:"

    public init(surface: String, color: UInt32? = nil, ring: Bool? = nil) {
        self.surface = surface
        self.color = color
        self.ring = ring
    }

    public init?(encoded: String?) {
        guard let encoded, encoded.hasPrefix(Self.prefix) else { return nil }
        let parts = encoded.dropFirst(Self.prefix.count).split(separator: "|").map(String.init)
        guard let surface = parts.first, !surface.isEmpty else { return nil }
        self.surface = surface
        for part in parts.dropFirst() {
            if part.hasPrefix("color=") {
                color = UInt32(part.dropFirst(6), radix: 16)
            } else if part.hasPrefix("ring=") {
                ring = part.dropFirst(5) == "1"
            }
        }
    }

    public var encoded: String {
        var text = Self.prefix + surface
        if let color { text += "|color=" + String(color, radix: 16) }
        if let ring { text += "|ring=" + (ring ? "1" : "0") }
        return text
    }
}

extension Notebook {
    private static let photoPrefix = "photo:"

    /// Wert von `coverStyle` für ein eigenes Foto als Cover.
    public static func coverValue(photoID: UUID) -> String {
        photoPrefix + photoID.lowercasedString
    }

    /// Das Foto, falls das Cover ein eigenes Foto ist.
    public var coverPhotoID: UUID? {
        guard coverStyle.hasPrefix(Self.photoPrefix) else { return nil }
        return UUID(uuidString: String(coverStyle.dropFirst(Self.photoPrefix.count)))
    }
}
