import Foundation

/// Seitenformate – in Punkten (1/72 Zoll), damit sie 1:1 gedruckt werden können.
public enum PageFormat: String, CaseIterable, Codable, Sendable {
    case standard, a4, a5, a3, b5, letter, legal, square, widescreen

    public var displayName: String {
        switch self {
        case .standard: "Standard"
        case .a4: "A4"
        case .a5: "A5"
        case .a3: "A3"
        case .b5: "B5"
        case .letter: "US Letter"
        case .legal: "US Legal"
        case .square: "Quadrat"
        case .widescreen: "Breitbild 16:9"
        }
    }

    /// Größe im Hochformat (Breitbild ist von Natur aus quer).
    public var portraitSize: (width: Double, height: Double) {
        switch self {
        case .standard: (612, 816)        // 3:4 wie das iPad-Display
        case .a4: (595.28, 841.89)
        case .a5: (419.53, 595.28)
        case .a3: (841.89, 1190.55)
        case .b5: (498.90, 708.66)
        case .letter: (612, 792)
        case .legal: (612, 1008)
        case .square: (612, 612)
        case .widescreen: (816, 459)
        }
    }

    public var allowsLandscape: Bool { self != .square && self != .widescreen }

    public func size(landscape: Bool) -> (width: Double, height: Double) {
        let s = portraitSize
        return landscape && allowsLandscape ? (s.height, s.width) : s
    }
}

public enum PaperPattern: String, CaseIterable, Codable, Sendable {
    case blank, lined, grid, dotted

    public var displayName: String {
        switch self {
        case .blank: "Blanko"
        case .lined: "Liniert"
        case .grid: "Kariert"
        case .dotted: "Sternenraster"
        }
    }

    /// Abstand der Linien/Punkte in Millimetern (wie bei Collegeblöcken).
    public var spacingMillimeters: Double {
        switch self {
        case .blank: 0
        case .lined: 8
        case .grid, .dotted: 5
        }
    }
}

public enum PaperColor: String, CaseIterable, Codable, Sendable {
    case white, ivory, gray, midnight

    public var displayName: String {
        switch self {
        case .white: "Weiß"
        case .ivory: "Elfenbein"
        case .gray: "Grau"
        case .midnight: "Mitternacht"
        }
    }

    public var rgba: UInt32 {
        switch self {
        case .white: 0xFDFDFBFF
        case .ivory: 0xFAF4E4FF
        case .gray: 0xEDEEF0FF
        case .midnight: 0x1E2130FF
        }
    }

    public var isDark: Bool { self == .midnight }
}

/// Papier einer Seite: Muster, Farbe, Format, Ausrichtung.
///
/// Gespeichert als Text in `pages.template` bzw. `notebooks.paper_template`,
/// z. B. "lined:ivory:a4" oder "grid:white:a5:quer". So braucht die
/// Datenbank keine neuen Spalten.
public struct PaperSpec: Hashable, Codable, Sendable {
    public var pattern: PaperPattern
    public var color: PaperColor
    public var format: PageFormat
    public var landscape: Bool

    public init(pattern: PaperPattern = .dotted, color: PaperColor = .white, format: PageFormat = .standard, landscape: Bool = false) {
        self.pattern = pattern
        self.color = color
        self.format = format
        self.landscape = landscape && format.allowsLandscape
    }

    public static let `default` = PaperSpec()

    /// Vorlage für das Deckblatt (statt Papier wird das Cover gezeigt).
    public static let coverTemplate = "cover"

    public var encoded: String {
        "\(pattern.rawValue):\(color.rawValue):\(format.rawValue)" + (landscape ? ":quer" : "")
    }

    /// Liest auch alte Werte ("stars", "lined" …) aus der Zeit vor den Formaten –
    /// damals waren alle Seiten A4.
    public init(encoded: String) {
        let parts = encoded.split(separator: ":").map(String.init)
        let legacy: [String: PaperPattern] = ["stars": .dotted, "lined": .lined, "grid": .grid, "blank": .blank]
        let pattern = parts.first.flatMap { PaperPattern(rawValue: $0) ?? legacy[$0] } ?? .dotted
        let color = parts.count > 1 ? PaperColor(rawValue: parts[1]) ?? .white : .white
        let format = parts.count > 2 ? PageFormat(rawValue: parts[2]) ?? .standard : .a4
        self.init(pattern: pattern, color: color, format: format, landscape: parts.contains("quer"))
    }

    public var pageSize: (width: Double, height: Double) {
        format.size(landscape: landscape)
    }

    /// Ränder in Punkten: oben Kopfzeile, links der Heftrand.
    public var margins: (top: Double, left: Double, bottom: Double, right: Double) {
        let mm = PenSettings.pointsPerMillimeter
        return (top: 18 * mm, left: 20 * mm, bottom: 12 * mm, right: 10 * mm)
    }
}
