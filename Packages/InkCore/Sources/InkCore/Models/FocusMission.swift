import Foundation

/// Eine Fokus-Mission: eine Aufgabe, eine Zeit, eine Rakete.
///
/// Wer die App verlässt, verliert Treibstoff. Kurze Blicke woanders hin sind
/// erlaubt. Ist der Tank leer, bleibt die Rakete stehen und lässt sich retten.
/// Reine Rechnung ohne Uhr: Jede Zeit wird von außen übergeben.
public struct FocusMission: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
        case flying, lost, completed
    }

    /// So lange darf man weg sein, ohne dass etwas passiert.
    public static let grace: TimeInterval = 10
    /// So lange reicht ein voller Tank außerhalb der App.
    public static let fullTank: TimeInterval = 300
    /// So viel Treibstoff gibt es bei einer Rettung.
    public static let rescueFuel = 0.5

    public let title: String
    public let duration: TimeInterval
    /// Start der Uhr. Liegt beim Countdown leicht in der Zukunft.
    public private(set) var startedAt: Date
    /// Zeit außerhalb der App, die nicht zählt.
    public private(set) var lostTime: TimeInterval = 0
    public private(set) var fuel = 1.0
    public private(set) var awaySince: Date?
    public private(set) var status = Status.flying
    /// Stand der Uhr, als die Rakete liegen blieb.
    private var frozenFocus: TimeInterval?

    public init(title: String, duration: TimeInterval, startedAt: Date) {
        self.title = title
        self.duration = duration
        self.startedAt = startedAt
    }

    /// Wie viel der Zeit schon geschafft ist.
    public func focused(at now: Date) -> TimeInterval {
        if status == .completed { return duration }
        if let frozenFocus { return frozenFocus }
        let end = min(now, awaySince ?? now)
        return max(0, min(duration, end.timeIntervalSince(startedAt) - lostTime))
    }

    public func remaining(at now: Date) -> TimeInterval {
        max(0, duration - focused(at: now))
    }

    public func progress(at now: Date) -> Double {
        duration <= 0 ? 1 : focused(at: now) / duration
    }

    /// Wird die Rakete gerade noch heruntergezählt?
    public func isCountingDown(at now: Date) -> Bool {
        status == .flying && now < startedAt
    }

    /// Die App wurde verlassen.
    public mutating func leave(at now: Date) {
        guard status == .flying, awaySince == nil else { return }
        awaySince = now
    }

    /// Zurück in der App. `lockedAt`: Das Gerät wurde gesperrt. Zeit danach zählt
    /// weiter als Fokus, denn wer das Gerät weglegt, lernt vielleicht auf Papier.
    public mutating func comeBack(at now: Date, lockedAt: Date? = nil) {
        guard let away = awaySince else { return }
        awaySince = nil
        var end = now
        if let lockedAt, lockedAt >= away { end = min(lockedAt, now) }
        let outside = max(0, end.timeIntervalSince(away))
        guard outside > Self.grace else {
            update(at: now)
            return
        }
        lostTime += outside
        fuel = max(0, fuel - (outside - Self.grace) / Self.fullTank)
        if fuel == 0 {
            frozenFocus = max(0, min(duration, now.timeIntervalSince(startedAt) - lostTime))
            status = .lost
        } else {
            update(at: now)
        }
    }

    /// Ist die Zeit um? Nur in der App kann eine Mission enden.
    public mutating func update(at now: Date) {
        guard status == .flying, awaySince == nil else { return }
        if focused(at: now) >= duration { status = .completed }
    }

    /// Rettungsmission: Es geht dort weiter, wo die Rakete liegen blieb.
    public mutating func rescue(at now: Date) {
        guard status == .lost else { return }
        startedAt = now.addingTimeInterval(-(frozenFocus ?? 0))
        lostTime = 0
        frozenFocus = nil
        fuel = Self.rescueFuel
        status = .flying
    }

    /// Wie viele Minuten die Mission am Ende zählt.
    public var minutes: Int { Int((duration / 60).rounded()) }

    /// Ab so vielen Minuten macht eine Mission den Tag zum Lerntag.
    /// Kürzere helfen beim Anfangen, sollen aber keine Päckchen erschleichen.
    public static let learningDayMinutes = 10

    public var countsAsLearningDay: Bool { minutes >= Self.learningDayMinutes }
}
