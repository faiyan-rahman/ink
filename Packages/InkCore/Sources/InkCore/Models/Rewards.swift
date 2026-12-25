import Foundation

/// Wie selten eine Karte ist. Die Stufe vergibt man selbst beim Hochladen.
public enum CardRarity: String, Codable, CaseIterable, Comparable, Sendable {
    case common, rare, epic, legendary

    /// Wie oft diese Stufe in hundert gezogenen Karten vorkommt.
    public var weight: Int {
        switch self {
        case .common: 62
        case .rare: 26
        case .epic: 10
        case .legendary: 2
        }
    }

    public var name: String {
        switch self {
        case .common: "Gewöhnlich"
        case .rare: "Selten"
        case .epic: "Episch"
        case .legendary: "Legendär"
        }
    }

    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    public static func < (a: CardRarity, b: CardRarity) -> Bool { a.rank < b.rank }
}

/// Eigene Sammelkarte oder Figur: einmal hochgeladen, dann aus Päckchen gezogen.
public struct Collectible: SyncableRecord {
    public static let tableName = "collectibles"

    public enum Kind: String, Codable, Sendable {
        case card, figure
    }

    public let id: UUID
    public let ownerID: UUID
    public var kind: Kind
    public var title: String
    public var imageID: UUID
    /// Aus der Zeit vor den Päckchen: Dieses Stück besitzt man schon.
    public var unlockedAt: Date?
    /// Optional, weil früher gespeicherte Stücke das Feld noch nicht haben.
    private var rarityValue: CardRarity?
    private var numberValue: Int?
    private var publishedValue: Bool?
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public var rarity: CardRarity {
        get { rarityValue ?? .common }
        set { rarityValue = newValue }
    }

    /// Für alle Benutzer sichtbar. Nur Admins dürfen das setzen (prüft die Datenbank).
    public var isPublished: Bool {
        get { publishedValue ?? false }
        set { publishedValue = newValue }
    }

    /// Nummer in der Sammlung.
    public var number: Int {
        get { numberValue ?? 0 }
        set { numberValue = newValue }
    }

    public init(
        id: UUID = UUID(),
        ownerID: UUID,
        kind: Kind,
        title: String,
        imageID: UUID,
        rarity: CardRarity = .common,
        number: Int = 0,
        isPublished: Bool = false,
        now: Date = Date()
    ) {
        self.id = id
        self.ownerID = ownerID
        self.kind = kind
        self.title = title
        self.imageID = imageID
        rarityValue = rarity
        numberValue = number
        publishedValue = isPublished
        unlockedAt = nil
        createdAt = now
        updatedAt = now
        clientUpdatedAt = now
        version = 0
        deletedAt = nil
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case kind, title
        case imageID = "image_id"
        case unlockedAt = "unlocked_at"
        case rarityValue = "rarity"
        case numberValue = "number"
        case publishedValue = "published"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case clientUpdatedAt = "client_updated_at"
        case version
        case deletedAt = "deleted_at"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(ownerID, forKey: .ownerID)
        try c.encode(kind, forKey: .kind)
        try c.encode(title, forKey: .title)
        try c.encode(imageID, forKey: .imageID)
        try c.encode(unlockedAt, forKey: .unlockedAt)
        try c.encode(rarity, forKey: .rarityValue)
        try c.encode(number, forKey: .numberValue)
        try c.encode(isPublished, forKey: .publishedValue)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

/// Wie viele Karten an einem Tag gelernt wurden, auf allen Geräten gleich.
public struct StudyDayRecord: SyncableRecord {
    public static let tableName = "study_days"

    public let id: UUID
    public let ownerID: UUID
    public var day: String
    public var reviews: Int
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(ownerID: UUID, day: String, reviews: Int = 0, now: Date = Date()) {
        id = Self.id(ownerID: ownerID, day: day)
        self.ownerID = ownerID
        self.day = day
        self.reviews = reviews
        createdAt = now
        updatedAt = now
        clientUpdatedAt = now
        version = 0
        deletedAt = nil
    }

    /// Pro Tag genau eine Zeile, egal auf welchem Gerät.
    public static func id(ownerID: UUID, day: String) -> UUID {
        HabitCheck.id(habitID: ownerID, day: day)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case day, reviews
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case clientUpdatedAt = "client_updated_at"
        case version
        case deletedAt = "deleted_at"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(ownerID, forKey: .ownerID)
        try c.encode(day, forKey: .day)
        try c.encode(reviews, forKey: .reviews)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

/// Die Zahlen, aus denen sich alle Belohnungen ergeben.
public struct RewardStats: Equatable, Sendable {
    public var bestStreak = 0
    public var perfectDays = 0
    public var reviews = 0
    /// Wochen mit mindestens `StudyWeeks.goal` Lerntagen.
    public var studyWeeks = 0

    public init(bestStreak: Int = 0, perfectDays: Int = 0, reviews: Int = 0, studyWeeks: Int = 0) {
        self.bestStreak = bestStreak
        self.perfectDays = perfectDays
        self.reviews = reviews
        self.studyWeeks = studyWeeks
    }
}

/// Ein Artefakt: wird durch Lernen verdient und steht dann in der Vitrine.
public struct Artifact: Identifiable, Equatable, Sendable {
    public enum Metric: Equatable, Sendable {
        case streak, perfectDays, reviews, studyWeeks
    }

    public let id: String
    public let name: String
    public let metric: Metric
    public let goal: Int
    /// Farbwelt im `ArtifactRenderer`.
    public let palette: Int
    public let seed: Int

    public func progress(in stats: RewardStats) -> Int {
        switch metric {
        case .streak: stats.bestStreak
        case .perfectDays: stats.perfectDays
        case .reviews: stats.reviews
        case .studyWeeks: stats.studyWeeks
        }
    }

    public func isEarned(by stats: RewardStats) -> Bool {
        progress(in: stats) >= goal
    }

    /// Was man dafür tun muss.
    public var requirement: String {
        switch metric {
        case .streak: "\(goal) Tage Serie"
        case .perfectDays: goal == 1 ? "1 perfekter Tag" : "\(goal) perfekte Tage"
        case .reviews: "\(goal) Karten gelernt"
        case .studyWeeks: goal == 1 ? "1 Lernwoche" : "\(goal) Lernwochen"
        }
    }

    /// Alle Artefakte. IDs nie ändern: Sie entscheiden, was schon gezeigt wurde.
    public static let all: [Artifact] = [
        Artifact(id: "week-1", name: "Erster Funke", metric: .studyWeeks, goal: 1, palette: 0, seed: 41),
        Artifact(id: "perfect-1", name: "Morgenröte", metric: .perfectDays, goal: 1, palette: 1, seed: 70),
        Artifact(id: "streak-3", name: "Gezeitenstein", metric: .streak, goal: 3, palette: 2, seed: 99),
        Artifact(id: "reviews-50", name: "Nachtblüte", metric: .reviews, goal: 50, palette: 3, seed: 128),
        Artifact(id: "streak-7", name: "Polarlicht", metric: .streak, goal: 7, palette: 2, seed: 157),
        Artifact(id: "perfect-7", name: "Rosennebel", metric: .perfectDays, goal: 7, palette: 1, seed: 186),
        Artifact(id: "week-4", name: "Tiefsee", metric: .studyWeeks, goal: 4, palette: 0, seed: 215),
        Artifact(id: "streak-14", name: "Amethyst", metric: .streak, goal: 14, palette: 3, seed: 244),
        Artifact(id: "reviews-500", name: "Galaxie", metric: .reviews, goal: 500, palette: 0, seed: 273),
        Artifact(id: "perfect-30", name: "Feuerherz", metric: .perfectDays, goal: 30, palette: 1, seed: 302),
        Artifact(id: "week-12", name: "Smaragd", metric: .studyWeeks, goal: 12, palette: 2, seed: 331),
        Artifact(id: "streak-30", name: "Sonnenkern", metric: .streak, goal: 30, palette: 4, seed: 360),
        Artifact(id: "reviews-5000", name: "Goldstaub", metric: .reviews, goal: 5000, palette: 4, seed: 389),
        Artifact(id: "perfect-100", name: "Krone", metric: .perfectDays, goal: 100, palette: 4, seed: 418),
        Artifact(id: "streak-100", name: "Ewigkeit", metric: .streak, goal: 100, palette: 4, seed: 447),
        Artifact(id: "week-52", name: "Ein ganzes Jahr", metric: .studyWeeks, goal: 52, palette: 3, seed: 476),
    ]
}

/// Lernwochen: die Währung der Sammlung.
public enum StudyWeeks {
    /// So viele Lerntage machen eine Lernwoche.
    public static let goal = 3

    private static func key(for day: String, calendar: Calendar) -> String? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return nil }
        let c = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return "\(c.yearForWeekOfYear ?? 0)-\(c.weekOfYear ?? 0)"
    }

    /// Wochen mit genug Lerntagen. Die Woche beginnt am Montag.
    public static func completed(days: Set<String>, calendar: Calendar = .iso8601Week) -> Int {
        var counts: [String: Int] = [:]
        for day in days {
            if let key = key(for: day, calendar: calendar) { counts[key, default: 0] += 1 }
        }
        return counts.values.filter { $0 >= goal }.count
    }

    /// Lerntage in der Woche von `now`.
    public static func daysThisWeek(days: Set<String>, now: Date = Date(), calendar: Calendar = .iso8601Week) -> Int {
        let today = StudyDay.string(from: now, calendar: calendar)
        guard let week = key(for: today, calendar: calendar) else { return 0 }
        return days.filter { key(for: $0, calendar: calendar) == week }.count
    }
}

extension Calendar {
    /// Wochen beginnen montags, in der Zeitzone des Geräts.
    public static var iso8601Week: Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        return calendar
    }
}

extension StudyDay {
    /// Die längste Serie, die es je gab.
    public static func longestStreak(checked: Set<String>, calendar: Calendar = .current) -> Int {
        let dates = checked.compactMap { day -> Date? in
            let parts = day.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        }.sorted()
        var best = 0, current = 0
        var previous: Date?
        for date in dates {
            if let previous, calendar.dateComponents([.day], from: previous, to: date).day == 1 {
                current += 1
            } else {
                current = 1
            }
            best = max(best, current)
            previous = date
        }
        return best
    }
}

/// Eine gezogene Karte. Dieselbe Karte kann viele solcher Zeilen haben.
public struct CardDraw: SyncableRecord {
    public static let tableName = "card_draws"

    public let id: UUID
    public let ownerID: UUID
    public var collectibleID: UUID
    public var packNumber: Int
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    public init(ownerID: UUID, collectibleID: UUID, packNumber: Int, slot: Int, now: Date = Date()) {
        id = Self.id(ownerID: ownerID, packNumber: packNumber, slot: slot)
        self.ownerID = ownerID
        self.collectibleID = collectibleID
        self.packNumber = packNumber
        createdAt = now
        updatedAt = now
        clientUpdatedAt = now
        version = 0
        deletedAt = nil
    }

    /// Öffnen zwei Geräte dasselbe Päckchen, entsteht jede Karte trotzdem nur einmal.
    public static func id(ownerID: UUID, packNumber: Int, slot: Int) -> UUID {
        HabitCheck.id(habitID: ownerID, day: String(packNumber * 10 + slot + 1))
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case collectibleID = "collectible_id"
        case packNumber = "pack_number"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case clientUpdatedAt = "client_updated_at"
        case version
        case deletedAt = "deleted_at"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(ownerID, forKey: .ownerID)
        try c.encode(collectibleID, forKey: .collectibleID)
        try c.encode(packNumber, forKey: .packNumber)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(version, forKey: .version)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

/// Kartenpäckchen: wann man eines bekommt und was darin liegt.
public enum CardPacks {
    public static let cardsPerPack = 3
    /// Ein Geschenk zum Start, damit man gleich sieht, wie es sich anfühlt.
    public static let starterPacks = 1

    public static func earned(studyWeeks: Int) -> Int {
        starterPacks + studyWeeks
    }

    /// Das nächste noch ungeöffnete Päckchen.
    public static func nextPack(earned: Int, opened: Set<Int>) -> Int? {
        (0..<max(0, earned)).first { !opened.contains($0) }
    }

    public static func available(earned: Int, opened: Set<Int>) -> Int {
        (0..<max(0, earned)).filter { !opened.contains($0) }.count
    }

    /// Zufällig, aber fest für jede Päckchen-Nummer: Neu öffnen ändert nichts.
    /// Dieselbe Karte kann mehrmals vorkommen. Die letzte Karte ist mindestens selten,
    /// falls es solche gibt, damit jedes Päckchen etwas Besonderes hat.
    public static func draw(packNumber: Int, from items: [Collectible]) -> [Collectible] {
        guard !items.isEmpty else { return [] }
        var random = SplitMix(seed: UInt64(truncatingIfNeeded: packNumber) &* 0x9E37_79B9 &+ 0x5EED)
        let ordered = items.sorted { $0.id.lowercasedString < $1.id.lowercasedString }
        return (0..<cardsPerPack).map { slot in
            let minimum: CardRarity = slot == cardsPerPack - 1 ? .rare : .common
            return drawOne(from: ordered, minimum: minimum, random: &random)
        }
    }

    private static func drawOne(from items: [Collectible], minimum: CardRarity, random: inout SplitMix) -> Collectible {
        var rarities = Set(items.map(\.rarity)).filter { $0 >= minimum }
        if rarities.isEmpty { rarities = Set(items.map(\.rarity)) }
        let ordered = CardRarity.allCases.filter { rarities.contains($0) }
        var roll = random.next(below: ordered.reduce(0) { $0 + $1.weight })
        var chosen = ordered[0]
        for rarity in ordered {
            if roll < rarity.weight {
                chosen = rarity
                break
            }
            roll -= rarity.weight
        }
        let pool = items.filter { $0.rarity == chosen }
        return pool[random.next(below: pool.count)]
    }

    /// Kleiner, gleichmäßiger Zufallsgenerator: überall dasselbe Ergebnis.
    private struct SplitMix {
        var state: UInt64

        init(seed: UInt64) {
            state = seed
        }

        mutating func next(below bound: Int) -> Int {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return Int(z % UInt64(max(1, bound)))
        }
    }
}

/// Zeichnet ein Artefakt: Rauch in Glas, Pixel für Pixel.
/// Rein rechnerisch, damit es überall gleich aussieht und sich testen lässt.
public enum ArtifactRenderer {
    public struct Palette: Sendable {
        public let stops: [UInt32]
        public let rim: UInt32
    }

    public static let palettes: [Palette] = [
        Palette(stops: [0x07062A, 0x1A1A8A, 0x3A3DF0, 0x22D3EE, 0xC8FFF5], rim: 0x7FB4FF),
        Palette(stops: [0x16041F, 0x6D0F5E, 0xE02D7B, 0xFF9A56, 0xFFF0C9], rim: 0xFFA6B8),
        Palette(stops: [0x011516, 0x064E4E, 0x0FB39A, 0x7DF0B0, 0xF4FFD8], rim: 0x8FF5DC),
        Palette(stops: [0x0C0620, 0x3B1A8C, 0x9B4DFF, 0xFF7AD9, 0xFFF1FB], rim: 0xC7A6FF),
        Palette(stops: [0x120C02, 0x5A3A08, 0xC78A1C, 0xFFD766, 0xFFFBE0], rim: 0xFFE3A0),
    ]

    private typealias RGB = (r: Double, g: Double, b: Double)

    private static func hash(_ x: Int, _ y: Int, _ s: Int) -> Double {
        var h = UInt32(truncatingIfNeeded: x) &* 374_761_393
            &+ UInt32(truncatingIfNeeded: y) &* 668_265_263
            &+ UInt32(truncatingIfNeeded: s) &* 2_147_483_647
        h = (h ^ (h >> 13)) &* 1_274_126_177
        return Double(h ^ (h >> 16)) / 4_294_967_296
    }

    private static func noise(_ x: Double, _ y: Double, _ s: Int) -> Double {
        let xf = x.rounded(.down), yf = y.rounded(.down)
        let xi = Int(xf), yi = Int(yf)
        let f = x - xf, g = y - yf
        let u = f * f * (3 - 2 * f), v = g * g * (3 - 2 * g)
        let a = hash(xi, yi, s), b = hash(xi + 1, yi, s), c = hash(xi, yi + 1, s), d = hash(xi + 1, yi + 1, s)
        return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
    }

    private static func fbm(_ px: Double, _ py: Double, _ s: Int) -> Double {
        var x = px, y = py, total = 0.0, amplitude = 0.5
        for octave in 0..<4 {
            total += amplitude * noise(x, y, s + octave * 17)
            x = x * 2.03 + 11.3
            y = y * 2.03 + 7.1
            amplitude *= 0.5
        }
        return total
    }

    private static func saturate(_ x: Double) -> Double { x < 0 ? 0 : (x > 1 ? 1 : x) }

    private static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = saturate((x - a) / (b - a))
        return t * t * (3 - 2 * t)
    }

    private static func rgb(_ hex: UInt32) -> RGB {
        (Double((hex >> 16) & 255) / 255, Double((hex >> 8) & 255) / 255, Double(hex & 255) / 255)
    }

    private static func ramp(_ stops: [RGB], _ value: Double) -> RGB {
        let t = saturate(value) * Double(stops.count - 1)
        let index = min(stops.count - 2, Int(t))
        let f = t - Double(index)
        let a = stops[index], b = stops[index + 1]
        return (a.r + (b.r - a.r) * f, a.g + (b.g - a.g) * f, a.b + (b.b - a.b) * f)
    }

    /// Ergebnis: RGBA, 8 Bit je Kanal, Farbe bereits mit Alpha multipliziert.
    public static func render(width: Int, height: Int, palette: Int, seed: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: width * height * 4)
        let chosen = palettes[abs(palette) % palettes.count]
        let stops = chosen.stops.map(rgb)
        let rim = rgb(chosen.rim)
        let hot = ramp(stops, 0.9)
        let seedValue = Double(seed)

        for py in 0..<height {
            for px in 0..<width {
                let X = (Double(px) + 0.5) / Double(width) * 2 - 1
                let Y = (Double(py) + 0.5) / Double(height) * 2 - 1
                let yy = Y / 0.96
                guard abs(yy) < 1 else { continue }
                // Ei: nach oben schmaler
                let wid = 0.88 * (1 - yy * yy).squareRoot() * (1 + 0.16 * yy)
                guard wid > 0, abs(X) < wid else { continue }

                let nx = X / wid
                let nz = (max(0, 1 - nx * nx)).squareRoot() * (max(0, 1 - yy * yy)).squareRoot()
                let fresnel = 1 - nz
                // Brechung: Inhalt nah am Rand wird gestaucht, wie in Glas
                let lens = 1 + 0.85 * fresnel * fresnel
                let ux = X * lens, uy = Y * lens

                // Rauch: verdrehtes Rauschen
                let q1 = fbm(ux * 1.5 + seedValue, uy * 1.5, seed)
                let q2 = fbm(ux * 1.5 + 5.2, uy * 1.5 + 1.3 + seedValue, seed + 3)
                let r1 = fbm(ux * 1.1 + 2.1 * q1 + 1.7, uy * 1.1 + 2.1 * q2 + 9.2, seed + 5)
                let r3 = fbm(ux * 1.1 + 2.1 * q1 + 8.3, uy * 1.1 + 2.1 * q2 + 2.8, seed + 7)
                let f = fbm(ux * 1.2 + 2.4 * r1, uy * 1.2 + 2.4 * r3, seed + 9)
                // Feine Fäden, dort wo das Rauschen kippt
                let ridge = min(1, abs(2 * fbm(ux * 1.7 + 1.8 * r1, uy * 1.7 + 1.8 * r3, seed + 11) - 1) * 5.5)
                let filament = (1 - ridge) * (1 - ridge) * (1 - ridge) * (1 - ridge)

                var c = ramp(stops, smooth(0.28, 0.78, f * 0.55 + r1 * 0.55))
                let glow = 0.22 + 1.5 * smooth(0.35, 0.75, f)
                c = (c.r * glow + hot.r * filament * 0.55, c.g * glow + hot.g * filament * 0.55, c.b * glow + hot.b * filament * 0.55)

                // Funken tief im Inneren
                let spark = hash(Int((ux * 70).rounded(.down)), Int((uy * 70).rounded(.down)), seed + 21)
                if spark > 0.9945 {
                    let a = (spark - 0.9945) / 0.0055 * 0.9
                    c = (c.r + a, c.g + a, c.b + a)
                }

                // Tiefe: Die Mitte leuchtet, zum Rand wird das Glas dunkel
                let depth = 0.05 + 1.1 * pow(nz, 1.5)
                c = (c.r * depth, c.g * depth, c.b * depth)
                // Licht sammelt sich unten im Glas
                let pool = smooth(0.1, 0.95, yy) * pow(nz, 0.6) * 0.22
                c = (c.r + hot.r * pool, c.g + hot.g * pool, c.b + hot.b * pool)
                // Randlicht
                let edge = pow(fresnel, 4.5) * 0.75
                c = (c.r + rim.r * edge, c.g + rim.g * edge, c.b + rim.b * edge)
                // Fenster-Reflexion oben links, weicher Schimmer unten rechts
                let hx = (X + 0.34) / 0.2, hy = (yy + 0.5) / 0.26
                let window = exp(-(hx * hx + hy * hy) * 1.1) * 0.42
                let lx = (X - 0.3) / 0.34, ly = (yy - 0.66) / 0.1
                let low = exp(-(lx * lx + ly * ly)) * 0.14
                c = (c.r + window + low, c.g + window + low, c.b + window + low)

                // Nach der Helligkeit abrollen: So bleiben die Farben satt.
                let lum = max(c.r, c.g, c.b, 0.0001)
                let tone = (1 - exp(-lum * 1.7)) / lum
                // Weiche Kante
                let alpha = saturate((wid - abs(X)) * Double(width) * 0.5) * saturate((1 - abs(yy)) * Double(height) * 0.5)
                let i = (py * width + px) * 4
                out[i] = UInt8(saturate(c.r * tone * alpha) * 255)
                out[i + 1] = UInt8(saturate(c.g * tone * alpha) * 255)
                out[i + 2] = UInt8(saturate(c.b * tone * alpha) * 255)
                out[i + 3] = UInt8(alpha * 255)
            }
        }
        return out
    }
}
