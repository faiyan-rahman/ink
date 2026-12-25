import Foundation

/// Die Striche einer Seite, mit Rückgängig/Wiederholen.
///
/// Rückgängig arbeitet mit Schnappschüssen: vor jeder Änderung wird die
/// Liste gemerkt. Das ist einfach und günstig, weil Swift-Arrays beim
/// Kopieren ihre Daten teilen, solange niemand sie ändert.
public struct InkDocument: Hashable, Sendable {
    public private(set) var strokes: [Stroke]
    public private(set) var elements: [PageElement]
    private var undoStack: [PageContent] = []
    private var redoStack: [PageContent] = []

    public static let undoLimit = 100

    public init(strokes: [Stroke] = [], elements: [PageElement] = []) {
        self.strokes = strokes
        self.elements = elements
    }

    public init(content: PageContent) {
        self.init(strokes: content.strokes, elements: content.elements)
    }

    /// Alles, was gespeichert werden muss.
    public var content: PageContent {
        PageContent(strokes: strokes, elements: elements)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// Jetzigen Stand merken (vor einer Änderung bzw. zu Beginn einer Geste).
    public mutating func checkpoint() {
        undoStack.append(content)
        if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    /// Letzten Merkpunkt verwerfen, weil doch nichts geändert wurde.
    public mutating func discardLastCheckpoint() {
        _ = undoStack.popLast()
    }

    /// Textblasen und Sticker ändern, ohne eigenen Rückgängig-Schritt.
    public mutating func mutateElements(_ change: (inout [PageElement]) -> Void) {
        change(&elements)
    }

    /// Ändern ohne eigenen Rückgängig-Schritt (z. B. während ein Radierer
    /// über die Seite fährt – vorher einmal `checkpoint()`).
    public mutating func mutate(_ change: (inout [Stroke]) -> Void) {
        change(&strokes)
    }

    public mutating func add(_ stroke: Stroke) {
        checkpoint()
        strokes.append(stroke)
    }

    public mutating func remove(ids: Set<UUID>) {
        guard strokes.contains(where: { ids.contains($0.id) }) else { return }
        checkpoint()
        strokes.removeAll { ids.contains($0.id) }
    }

    /// Lasso: ausgewählte Striche verschieben/drehen/skalieren.
    public mutating func transform(ids: Set<UUID>, by transform: InkTransform) {
        guard !ids.isEmpty else { return }
        checkpoint()
        strokes = strokes.map { ids.contains($0.id) ? $0.transformed(transform) : $0 }
    }

    public mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(content)
        strokes = previous.strokes
        elements = previous.elements
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(content)
        strokes = next.strokes
        elements = next.elements
    }

    /// Fläche aller Striche (z. B. für Vorschaubilder).
    public var bounds: InkRect? {
        guard let first = strokes.first else { return nil }
        return strokes.dropFirst().reduce(first.bounds) { $0.union($1.bounds) }
    }
}

// MARK: - Speicherformat

/// Kompaktes Binärformat für die Striche einer Seite (Datei in Storage).
///
/// Aufbau (Little Endian):
///   "ESRO" · Version (UInt16) · Anzahl Striche (UInt32)
///   je Strich: UUID (16 Byte) · Stift (UInt8) · Farbe RGBA (UInt32) ·
///              Breite (Float32) · Anzahl Punkte (UInt32)
///   je Punkt:  x, y (Float32) · Druck, Neigung, Richtung (je UInt8) ·
///              Zeit in ms (UInt32)
/// 15 Byte pro Punkt – eine voll beschriebene Seite hat meist unter 1 MB.
///
/// Ab Version 2 folgen Textblasen und Sticker:
///   Länge (UInt32) · die Elemente als JSON
/// Seiten ohne Elemente bleiben in Version 1.
public enum InkCodec {
    public static let version: UInt16 = 1
    static let versionWithElements: UInt16 = 2
    private static let magic: [UInt8] = Array("ESRO".utf8)

    public enum DecodingError: Error, Equatable {
        case notAnInkFile
        case unsupportedVersion(UInt16)
        case truncated
    }

    public static func encode(_ content: PageContent) throws -> Data {
        guard !content.elements.isEmpty else { return encode(content.strokes) }
        var out = encode(content.strokes, version: versionWithElements)
        let elements = try JSONEncoder().encode(content.elements)
        out.appendLE(UInt32(elements.count))
        out.append(elements)
        return out
    }

    public static func encode(_ strokes: [Stroke]) -> Data {
        encode(strokes, version: version)
    }

    private static func encode(_ strokes: [Stroke], version: UInt16) -> Data {
        var out = Data()
        out.reserveCapacity(10 + strokes.reduce(0) { $0 + 29 + $1.samples.count * 15 })
        out.append(contentsOf: magic)
        out.appendLE(version)
        out.appendLE(UInt32(strokes.count))
        for stroke in strokes {
            withUnsafeBytes(of: stroke.id.uuid) { out.append(contentsOf: $0) }
            out.append(UInt8(PenKind.allCases.firstIndex(of: stroke.pen) ?? 0))
            out.appendLE(stroke.color.rgba)
            out.appendLE(Float32(stroke.width).bitPattern)
            out.appendLE(UInt32(stroke.samples.count))
            for s in stroke.samples {
                out.appendLE(Float32(s.location.x).bitPattern)
                out.appendLE(Float32(s.location.y).bitPattern)
                out.append(quantize(s.pressure, max: 1))
                out.append(quantize(s.altitude, max: .pi / 2))
                out.append(quantize(normalizedAngle(s.azimuth), max: 2 * .pi))
                out.appendLE(UInt32(max(0, min(Double(UInt32.max), (s.time * 1000).rounded()))))
            }
        }
        return out
    }

    public static func decode(_ data: Data) throws -> [Stroke] {
        try decodeContent(data).strokes
    }

    public static func decodeContent(_ data: Data) throws -> PageContent {
        var reader = ByteReader(bytes: [UInt8](data))
        guard try reader.bytes(4) == magic else { throw DecodingError.notAnInkFile }
        let fileVersion = try reader.uint16()
        guard fileVersion == version || fileVersion == versionWithElements else { throw DecodingError.unsupportedVersion(fileVersion) }
        let count = try reader.uint32()
        var strokes: [Stroke] = []
        strokes.reserveCapacity(Int(min(count, 100_000)))
        for _ in 0..<count {
            let idBytes = try reader.bytes(16)
            let id = UUID(uuid: (idBytes[0], idBytes[1], idBytes[2], idBytes[3], idBytes[4], idBytes[5], idBytes[6], idBytes[7],
                                 idBytes[8], idBytes[9], idBytes[10], idBytes[11], idBytes[12], idBytes[13], idBytes[14], idBytes[15]))
            let penIndex = Int(try reader.uint8())
            let pen = penIndex < PenKind.allCases.count ? PenKind.allCases[penIndex] : .ballpoint
            let color = InkColor(rgba: try reader.uint32())
            let width = Double(Float32(bitPattern: try reader.uint32()))
            let sampleCount = try reader.uint32()
            var samples: [StrokeSample] = []
            samples.reserveCapacity(Int(min(sampleCount, 1_000_000)))
            for _ in 0..<sampleCount {
                let x = Double(Float32(bitPattern: try reader.uint32()))
                let y = Double(Float32(bitPattern: try reader.uint32()))
                let pressure = Double(try reader.uint8()) / 255
                let altitude = Double(try reader.uint8()) / 255 * (.pi / 2)
                let azimuth = Double(try reader.uint8()) / 255 * (2 * .pi)
                let time = Double(try reader.uint32()) / 1000
                samples.append(StrokeSample(location: InkPoint(x, y), pressure: pressure, altitude: altitude, azimuth: azimuth, time: time))
            }
            strokes.append(Stroke(id: id, pen: pen, color: color, width: width, samples: samples))
        }
        guard fileVersion == versionWithElements else { return PageContent(strokes: strokes) }
        let length = try reader.uint32()
        let json = Data(try reader.bytes(Int(length)))
        return PageContent(strokes: strokes, elements: try JSONDecoder().decode([PageElement].self, from: json))
    }

    private static func quantize(_ value: Double, max: Double) -> UInt8 {
        UInt8(Swift.max(0, Swift.min(255, (value / max * 255).rounded())))
    }

    private static func normalizedAngle(_ a: Double) -> Double {
        let full = 2 * Double.pi
        let r = a.truncatingRemainder(dividingBy: full)
        return r < 0 ? r + full : r
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    mutating func appendLE(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8(value >> 24))
    }
}

private struct ByteReader {
    let storage: [UInt8]
    var offset = 0

    init(bytes: [UInt8]) {
        storage = bytes
    }

    mutating func bytes(_ n: Int) throws -> [UInt8] {
        guard offset + n <= storage.count else { throw InkCodec.DecodingError.truncated }
        defer { offset += n }
        return Array(storage[offset..<(offset + n)])
    }

    mutating func uint8() throws -> UInt8 {
        try bytes(1)[0]
    }

    mutating func uint16() throws -> UInt16 {
        let b = try bytes(2)
        return UInt16(b[0]) | UInt16(b[1]) << 8
    }

    mutating func uint32() throws -> UInt32 {
        let b = try bytes(4)
        return UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24
    }
}
