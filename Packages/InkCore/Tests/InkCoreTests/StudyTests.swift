import Foundation
import Testing
@testable import InkCore

@Suite("Lernwerkzeuge")
struct StudyTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    private func card() -> Card {
        Card(ownerID: Fixture.userA, deckID: UUID(), frontText: "Frage", now: Fixture.t0)
    }

    @Test("Abstände wachsen bei „Gut“: 1 Tag, 3 Tage, dann mit der Leichtigkeit")
    func goodIntervals() {
        var c = card()
        c = CardScheduler.reviewed(c, rating: .good, now: Fixture.t0)
        #expect(c.intervalDays == 1)
        c = CardScheduler.reviewed(c, rating: .good, now: Fixture.t0)
        #expect(c.intervalDays == 3)
        c = CardScheduler.reviewed(c, rating: .good, now: Fixture.t0)
        #expect(c.intervalDays == 8) // 3 × 2,5 aufgerundet
        #expect(c.dueAt == Fixture.t(8 * 86_400))
    }

    @Test("„Nochmal“ setzt zurück, kommt gleich wieder und macht die Karte schwerer")
    func again() {
        var c = card()
        c.repetitions = 5
        c.intervalDays = 30
        let next = CardScheduler.reviewed(c, rating: .again, now: Fixture.t0)
        #expect(next.repetitions == 0)
        #expect(next.lapses == 1)
        #expect(next.intervalDays == 0)
        #expect(next.dueAt == Fixture.t(CardScheduler.againDelay))
        #expect(next.ease < c.ease)
    }

    @Test("Die Leichtigkeit fällt nie unter das Minimum")
    func minimumEase() {
        var c = card()
        for _ in 0..<30 { c = CardScheduler.reviewed(c, rating: .again, now: Fixture.t0) }
        #expect(c.ease == CardScheduler.minimumEase)
    }

    @Test("„Einfach“ springt weiter als „Gut“, „Schwer“ bleibt dahinter")
    func ratingsOrdered() {
        var c = card()
        c.repetitions = 3
        c.intervalDays = 10
        let hard = CardScheduler.reviewed(c, rating: .hard, now: Fixture.t0).intervalDays
        let good = CardScheduler.reviewed(c, rating: .good, now: Fixture.t0).intervalDays
        let easy = CardScheduler.reviewed(c, rating: .easy, now: Fixture.t0).intervalDays
        #expect(hard < good)
        #expect(good < easy)
    }

    @Test("Beschriftung der Knöpfe")
    func labels() {
        #expect(CardScheduler.label(for: .again, card: card()) == "10 Min.")
        #expect(CardScheduler.label(for: .good, card: card()) == "1 Tag")
        #expect(CardScheduler.label(for: .easy, card: card()) == "4 Tage")
    }

    @Test("Kalendertag richtet sich nach der Zeitzone")
    func days() {
        // 1.800.000.000 = 15.01.2027, 08:00 UTC
        #expect(StudyDay.string(from: Fixture.t0, calendar: calendar) == "2027-01-15")
        #expect(StudyDay.string(offset: -15, from: Fixture.t0, calendar: calendar) == "2026-12-31")
    }

    @Test("Serie zählt zusammenhängende Tage, und heute darf noch offen sein")
    func streaks() {
        func day(_ offset: Int) -> String { StudyDay.string(offset: offset, from: Fixture.t0, calendar: calendar) }
        #expect(StudyDay.streak(checked: [], now: Fixture.t0, calendar: calendar) == 0)
        #expect(StudyDay.streak(checked: [day(0), day(-1), day(-2)], now: Fixture.t0, calendar: calendar) == 3)
        #expect(StudyDay.streak(checked: [day(-1), day(-2)], now: Fixture.t0, calendar: calendar) == 2)
        #expect(StudyDay.streak(checked: [day(0), day(-2)], now: Fixture.t0, calendar: calendar) == 1)
        #expect(StudyDay.streak(checked: [day(-2)], now: Fixture.t0, calendar: calendar) == 0)
    }

    @Test("Haken: auf jedem Gerät dieselbe ID, je Tag eine andere")
    func checkIDs() {
        let habit = UUID()
        #expect(HabitCheck.id(habitID: habit, day: "2026-12-25") == HabitCheck.id(habitID: habit, day: "2026-12-25"))
        #expect(HabitCheck.id(habitID: habit, day: "2026-12-25") != HabitCheck.id(habitID: habit, day: "2026-12-26"))
        #expect(HabitCheck.id(habitID: habit, day: "2026-12-25") != HabitCheck.id(habitID: UUID(), day: "2026-12-25"))
    }

    @Test("Heute-Liste: offen und überfällig ja, Zukunft und früher Erledigtes nein")
    func todayList() {
        let today = "2027-01-15"
        func task(_ due: String?) -> StudyTask { StudyTask(ownerID: Fixture.userA, title: "x", dueDay: due, now: Fixture.t0) }
        #expect(task(nil).isForToday(today: today, calendar: calendar))
        #expect(task("2027-01-15").isForToday(today: today, calendar: calendar))
        #expect(task("2027-01-10").isForToday(today: today, calendar: calendar))
        #expect(!task("2027-01-16").isForToday(today: today, calendar: calendar))

        var doneToday = task("2027-01-10")
        doneToday.completedAt = Fixture.t0
        #expect(doneToday.isForToday(today: today, calendar: calendar))
        var doneEarlier = task("2027-01-10")
        doneEarlier.completedAt = Fixture.t(-3 * 86_400)
        #expect(!doneEarlier.isForToday(today: today, calendar: calendar))
    }

    @Test("Alle neuen Datensätze überleben den Weg und schreiben Leeres als null")
    func coding() throws {
        let records: [any SyncableRecord] = [
            Deck(ownerID: Fixture.userA, name: "Mathe", now: Fixture.t0),
            card(),
            StudyTask(ownerID: Fixture.userA, title: "Lesen", now: Fixture.t0),
            Habit(ownerID: Fixture.userA, name: "Lernen", now: Fixture.t0),
            HabitCheck(ownerID: Fixture.userA, habitID: UUID(), day: "2027-01-15", now: Fixture.t0),
        ]
        func check<R: SyncableRecord>(_ record: R) throws {
            let data = try JSONEncoder().encode(record)
            #expect(try JSONDecoder().decode(R.self, from: data) == record)
            #expect(try Fixture.jsonObject(record)["deleted_at"] is NSNull)
        }
        for record in records { try check(record) }
    }

    @Test("Lernkarte nutzt die Spaltennamen der Datenbank")
    func cardColumns() throws {
        let json = try Fixture.jsonObject(card())
        #expect(json["front_image_id"] is NSNull)
        #expect(json["front_text"] as? String == "Frage")
        #expect(json["interval_days"] as? Int == 0)
        #expect(json["ease"] as? Double == CardScheduler.startEase)
    }
}
