import Foundation
@testable import InkCore

/// Feste Werte, damit Tests reproduzierbar sind.
enum Fixture {
    static let userA = UUID(uuidString: "AAAAAAAA-0000-4000-8000-000000000001")!
    static let userB = UUID(uuidString: "BBBBBBBB-0000-4000-8000-000000000002")!
    static let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    static func t(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }

    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    /// Kodiert einen Wert und liefert das JSON-Objekt als Dictionary.
    static func jsonObject<T: Encodable>(_ value: T) throws -> [String: Any] {
        let data = try encoder.encode(value)
        return try JSONSerialization.jsonObject(with: data) as! [String: Any]
    }
}
