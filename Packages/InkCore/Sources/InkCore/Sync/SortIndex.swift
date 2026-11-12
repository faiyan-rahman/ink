import Foundation

/// Reihenfolge per Kommazahl ("fractional indexing").
///
/// Warum nicht 0, 1, 2, …? Wenn man eine Seite zwischen 1 und 2 schiebt,
/// müsste man alle folgenden umnummerieren – das sind viele geänderte Zeilen
/// und auf zwei Geräten gleichzeitig garantiert ein Konflikt. Mit Kommazahlen
/// bekommt nur die verschobene Seite einen neuen Wert (1.5).
///
/// Double hat ~52 Bit Genauigkeit: Nach ~50-mal "genau in dieselbe Lücke"
/// wird es eng. Dann `needsRebalance` → einmal neu durchnummerieren.
public enum SortIndex {
    public static let step = 1024.0

    /// Wert zwischen zwei Nachbarn (nil = Anfang bzw. Ende der Liste).
    public static func between(_ before: Double?, _ after: Double?) -> Double {
        switch (before, after) {
        case (nil, nil): return 0
        case (let b?, nil): return b + step
        case (nil, let a?): return a - step
        case (let b?, let a?): return (b + a) / 2
        }
    }

    /// Wert, um ein Element an Position `index` in `sorted` einzufügen.
    public static func forInsertion(at index: Int, in sorted: [Double]) -> Double {
        let before = index > 0 && index - 1 < sorted.count ? sorted[index - 1] : nil
        let after = index < sorted.count ? sorted[index] : nil
        return between(before, after)
    }

    /// Sind zwei Nachbarn so dicht beieinander, dass wir neu verteilen sollten?
    public static func needsRebalance(_ sorted: [Double]) -> Bool {
        zip(sorted, sorted.dropFirst()).contains { a, b in
            b - a < 1e-6 * max(1, abs(a))
        }
    }

    /// Gleichmäßig neu verteilen (0, 1024, 2048, …).
    public static func rebalanced(count: Int) -> [Double] {
        (0..<count).map { Double($0) * step }
    }
}
