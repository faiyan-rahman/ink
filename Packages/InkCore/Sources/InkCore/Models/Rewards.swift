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
    /// Optional, weil früher gespeicherte Tage die Felder noch nicht haben.
    private var missionsValue: Int?
    private var focusMinutesValue: Int?
    public let createdAt: Date
    public var updatedAt: Date
    public var clientUpdatedAt: Date
    public var version: Int64
    public var deletedAt: Date?

    /// Geschaffte Fokus-Missionen an diesem Tag.
    public var missions: Int {
        get { missionsValue ?? 0 }
        set { missionsValue = newValue }
    }

    public var focusMinutes: Int {
        get { focusMinutesValue ?? 0 }
        set { focusMinutesValue = newValue }
    }

    /// Zählt für die Lernwoche: Karten gelernt oder eine Mission geschafft.
    public var isLearningDay: Bool { reviews > 0 || missions > 0 }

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
        case missionsValue = "missions"
        case focusMinutesValue = "focus_minutes"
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
        try c.encode(missions, forKey: .missionsValue)
        try c.encode(focusMinutes, forKey: .focusMinutesValue)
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

/// Ein Edelstein: wird durch Lernen verdient und liegt dann in der Vitrine.
/// Je seltener der Stein, desto länger der Weg dorthin.
public struct Artifact: Identifiable, Equatable, Sendable {
    public enum Metric: Equatable, Sendable {
        case streak, perfectDays, reviews, studyWeeks
    }

    public let id: String
    public let name: String
    public let metric: Metric
    public let goal: Int
    /// Name des fertig gerechneten Bildes (`gem-<name>-<Lichtzustand>.webp` in den Ressourcen der App).
    public let gem: String
    /// Wie kostbar der Stein ist.
    public let rarity: CardRarity
    /// Ein kleines Stück Wissen für die Ansicht.
    public let fact: String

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

    /// Alle Edelsteine. IDs nie ändern: Sie entscheiden, was schon verdient ist.
    public static let all: [Artifact] = [
        Artifact(
            id: "week-1", name: "Citrin", metric: .studyWeeks, goal: 1, gem: "citrin", rarity: .common,
            fact: "Natürlicher Citrin ist selten. Das meiste im Handel ist erhitzter Amethyst."),
        Artifact(
            id: "perfect-1", name: "Amethyst", metric: .perfectDays, goal: 1, gem: "amethyst", rarity: .common,
            fact: "Der Name kommt aus dem Griechischen und heißt „nicht betrunken“."),
        Artifact(
            id: "streak-3", name: "Mondstein", metric: .streak, goal: 3, gem: "mondstein", rarity: .common,
            fact: "Licht streut zwischen hauchdünnen Schichten. So entsteht der blaue Schleier."),
        Artifact(
            id: "reviews-50", name: "Tigerauge", metric: .reviews, goal: 50, gem: "tigerauge", rarity: .common,
            fact: "Feine Fasern werfen ein Lichtband, das beim Kippen wandert."),
        Artifact(
            id: "streak-7", name: "Malachit", metric: .streak, goal: 7, gem: "malachit", rarity: .rare,
            fact: "Jedes Band ist eine Schicht, die kupferhaltiges Wasser abgesetzt hat."),
        Artifact(
            id: "perfect-7", name: "Morganit", metric: .perfectDays, goal: 7, gem: "morganit", rarity: .rare,
            fact: "Der rosa Verwandte des Smaragds, benannt nach J. P. Morgan."),
        Artifact(
            id: "week-4", name: "Labradorit", metric: .studyWeeks, goal: 4, gem: "labradorit", rarity: .rare,
            fact: "Benannt nach der Halbinsel Labrador. Sein Schiller zeigt sich nur aus dem richtigen Winkel."),
        Artifact(
            id: "streak-14", name: "Feueropal", metric: .streak, goal: 14, gem: "feueropal", rarity: .rare,
            fact: "Kommt vor allem aus Mexiko und leuchtet auch ohne Farbenspiel orange."),
        Artifact(
            id: "reviews-500", name: "Sternrubin", metric: .reviews, goal: 500, gem: "sternrubin", rarity: .epic,
            fact: "Feine Nadeln im Stein formen den sechsstrahligen Stern."),
        Artifact(
            id: "perfect-30", name: "Smaragd", metric: .perfectDays, goal: 30, gem: "smaragd", rarity: .epic,
            fact: "Fast jeder hat Einschlüsse. Man nennt sie „Jardin“, französisch für Garten."),
        Artifact(
            id: "week-12", name: "Saphir", metric: .studyWeeks, goal: 12, gem: "saphir", rarity: .epic,
            fact: "Derselbe Stoff wie Rubin: Korund. Nur die Spurenelemente sind andere."),
        Artifact(
            id: "streak-30", name: "Rubin", metric: .streak, goal: 30, gem: "rubin", rarity: .epic,
            fact: "Chrom färbt ihn rot und lässt ihn unter UV-Licht sogar leuchten."),
        Artifact(
            id: "reviews-5000", name: "Paraíba-Turmalin", metric: .reviews, goal: 5000, gem: "paraiba", rarity: .legendary,
            fact: "Erst in den 1980ern in Brasilien entdeckt. Kupfer gibt ihm das Neonblau."),
        Artifact(
            id: "perfect-100", name: "Edelopal", metric: .perfectDays, goal: 100, gem: "edelopal", rarity: .legendary,
            fact: "Winzige Kieselkugeln zerlegen das Licht in alle Farben."),
        Artifact(
            id: "streak-100", name: "Schwarzer Opal", metric: .streak, goal: 100, gem: "schwarzopal", rarity: .legendary,
            fact: "Der begehrteste Opal, vor allem aus Lightning Ridge in Australien."),
        Artifact(
            id: "week-52", name: "Diamant", metric: .studyWeeks, goal: 52, gem: "diamant", rarity: .legendary,
            fact: "Entstand vor Milliarden von Jahren tief im Erdmantel."),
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
