import Foundation
import Testing
@testable import InkCore

@Suite("Belohnungen")
struct RewardTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    @Test("Artefakte werden beim Erreichen des Ziels verdient")
    func earning() {
        let artifact = Artifact.all.first { $0.id == "streak-7" }!
        #expect(!artifact.isEarned(by: RewardStats(bestStreak: 6)))
        #expect(artifact.isEarned(by: RewardStats(bestStreak: 7)))
        #expect(artifact.requirement == "7 Tage Serie")
    }

    @Test("Keine doppelten IDs, alle Farbwelten vorhanden")
    func catalog() {
        #expect(Set(Artifact.all.map(\.id)).count == Artifact.all.count)
        #expect(Artifact.all.allSatisfy { ArtifactRenderer.palettes.indices.contains($0.palette) })
    }

    @Test("Eine Lernwoche braucht drei Lerntage in derselben Woche")
    func weeks() {
        // 2027-01-11 ist ein Montag
        let full: Set<String> = ["2027-01-11", "2027-01-13", "2027-01-17"]
        #expect(StudyWeeks.completed(days: full, calendar: calendar) == 1)
        #expect(StudyWeeks.completed(days: ["2027-01-11", "2027-01-13"], calendar: calendar) == 0)
        // Sonntag und Montag liegen in verschiedenen Wochen
        #expect(StudyWeeks.completed(days: ["2027-01-16", "2027-01-17", "2027-01-18"], calendar: calendar) == 0)
        #expect(StudyWeeks.daysThisWeek(days: full, now: Fixture.t0, calendar: calendar) == 3)
    }

    @Test("Längste Serie findet die beste, auch wenn sie vorbei ist")
    func longest() {
        let days: Set<String> = ["2027-01-01", "2027-01-02", "2027-01-03", "2027-01-10", "2027-01-11"]
        #expect(StudyDay.longestStreak(checked: days, calendar: calendar) == 3)
        #expect(StudyDay.longestStreak(checked: [], calendar: calendar) == 0)
        // über den Monatswechsel
        #expect(StudyDay.longestStreak(checked: ["2027-01-31", "2027-02-01"], calendar: calendar) == 2)
    }

    private func item(unlocked: Bool = false) -> Collectible {
        var item = Collectible(ownerID: Fixture.userA, kind: .card, title: "Fjord", imageID: UUID(), now: Fixture.t0)
        if unlocked { item.unlockedAt = Fixture.t0 }
        return item
    }

    @Test("Pro Lernwoche wird ein Stück frei, auf allen Geräten dasselbe")
    func unlocks() {
        let items = [item(unlocked: true), item(), item(), item()]
        #expect(CollectibleUnlocks.next(items: items, earnedWeeks: 1).isEmpty)
        let next = CollectibleUnlocks.next(items: items, earnedWeeks: 3)
        #expect(next.count == 2)
        #expect(next == CollectibleUnlocks.next(items: items.reversed(), earnedWeeks: 3))
        #expect(CollectibleUnlocks.next(items: items, earnedWeeks: 99).count == 3)
    }

    @Test("Bild: Ecken durchsichtig, Mitte deckend, gleiche Werte gleiches Bild")
    func rendering() {
        let a = ArtifactRenderer.render(width: 40, height: 52, palette: 0, seed: 41)
        #expect(a.count == 40 * 52 * 4)
        #expect(a[3] == 0)
        #expect(a[(26 * 40 + 20) * 4 + 3] == 255)
        #expect(a == ArtifactRenderer.render(width: 40, height: 52, palette: 0, seed: 41))
        #expect(a != ArtifactRenderer.render(width: 40, height: 52, palette: 0, seed: 42))
        // Farbe nie heller als Alpha erlaubt (vormultipliert)
        for i in stride(from: 0, to: a.count, by: 4) {
            #expect(a[i] <= a[i + 3] && a[i + 1] <= a[i + 3] && a[i + 2] <= a[i + 3])
        }
    }

    @Test("Neue Datensätze nutzen die Spaltennamen")
    func columns() throws {
        let json = try Fixture.jsonObject(item())
        #expect(json["kind"] as? String == "card")
        #expect(json["image_id"] is String)
        #expect(json["unlocked_at"] is NSNull)
        #expect(try Fixture.jsonObject(StudyDayRecord(ownerID: Fixture.userA, day: "2027-01-15", reviews: 3, now: Fixture.t0))["reviews"] as? Int == 3)
    }
}

@Suite("Lernplan importieren")
struct PlanImporterTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    private func parse(_ text: String) -> PlanImporter.Result {
        // Fixture.t0 = Freitag, 15.01.2027
        PlanImporter.parse(text, now: Fixture.t0, calendar: calendar)
    }

    private func parts(_ date: Date?) -> [Int] {
        guard let date else { return [] }
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return [c.year!, c.month!, c.day!, c.hour!, c.minute!]
    }

    @Test("Die empfohlene Vorlage wird vollständig erkannt")
    func template() {
        let result = parse(PlanImporter.template)
        let plan = result.items.filter { $0.title.hasPrefix("Mathe") || $0.title.contains("Vokabeln") || $0.title.contains("Skript") || $0.title.contains("Klausur Mathe") }
        #expect(plan.count == 4)
        let first = plan[0]
        #expect(first.title == "Mathe: Integrale wiederholen")
        #expect(parts(first.start) == [2027, 1, 15, 16, 0])
        #expect(first.minutes == 90)
        #expect(plan[1].minutes == 45)
        #expect(plan[2].isTask)
        #expect(plan[2].day == "2027-01-15")
        #expect(plan[3].isExam)
    }

    @Test("Verschiedene Schreibweisen für Datum und Uhrzeit")
    func formats() {
        #expect(parts(parse("15.01.2027 16:00 Mathe").items.first?.start) == [2027, 1, 15, 16, 0])
        #expect(parts(parse("2027-01-16 09:30 Physik").items.first?.start) == [2027, 1, 16, 9, 30])
        #expect(parts(parse("20.01. 14 Uhr Chemie").items.first?.start) == [2027, 1, 20, 14, 0])
        #expect(parts(parse("20. Januar 8.15 Uhr Bio").items.first?.start) == [2027, 1, 20, 8, 15])
        #expect(parts(parse("January 20, 2027 10:00 Art").items.first?.start) == [2027, 1, 20, 10, 0])
        #expect(parts(parse("Montag 16:00 Mathe").items.first?.start) == [2027, 1, 18, 16, 0])
        #expect(parts(parse("morgen 10:00 Lernen").items.first?.start) == [2027, 1, 16, 10, 0])
    }

    @Test("Dauer aus Bereich, Minuten oder Stunden, sonst eine Stunde")
    func durations() {
        #expect(parse("15.01. 16:00-17:30 A").items.first?.minutes == 90)
        #expect(parse("15.01. 16-18 Uhr A").items.first?.minutes == 120)
        #expect(parse("15.01. 16:00 A (45 min)").items.first?.minutes == 45)
        #expect(parse("15.01. 16:00 A 1,5h").items.first?.minutes == 90)
        #expect(parse("15.01. 16:00 A").items.first?.minutes == 60)
    }

    @Test("Überschrift gilt für die folgenden Zeilen, Tabellen werden verstanden")
    func context() {
        let result = parse("""
        # Woche 1
        ## Montag, 18.01.2027
        - 10:00 Mathe
        | 20.01.2027 | 14:00 | Physik |
        |---|---|---|
        """)
        #expect(result.items.map(\.title) == ["Mathe", "Physik"])
        #expect(parts(result.items[0].start) == [2027, 1, 18, 10, 0])
        #expect(parts(result.items[1].start) == [2027, 1, 20, 14, 0])
    }

    @Test("Ohne Uhrzeit wird es eine Aufgabe, Prüfungen bekommen einen Termin")
    func tasksAndExams() {
        let result = parse("""
        ## 18.01.2027
        - Kapitel 3 lesen
        - Klausur Mathe
        """)
        #expect(result.items[0].isTask)
        #expect(result.items[0].day == "2027-01-18")
        #expect(result.items[1].isExam)
        #expect(parts(result.items[1].start) == [2027, 1, 18, 9, 0])
    }

    @Test("Unklares wird nicht geraten, sondern gezeigt")
    func ignored() {
        let result = parse("Viel Erfolg beim Lernen!\n- [ ] Offene Aufgabe")
        #expect(result.ignored == ["Viel Erfolg beim Lernen!"])
        #expect(result.items.map(\.title) == ["Offene Aufgabe"])
        #expect(result.items[0].day == nil)
    }

    @Test("Datum ohne Jahr, das lange vorbei ist, meint das nächste Jahr")
    func nextYear() {
        #expect(parts(parse("10.03. 10:00 Frühjahr").items.first?.start) == [2027, 3, 10, 10, 0])
        #expect(parts(parse("01.10. 10:00 Herbst").items.first?.start) == [2027, 10, 1, 10, 0])
        // 15.01.2027: Der 05.01. ist erst zehn Tage her, bleibt also in diesem Jahr.
        #expect(parts(parse("05.01. 10:00 Neulich").items.first?.start) == [2027, 1, 5, 10, 0])
    }

    @Test("Wörter wie \"do\" oder Zahlen im Titel werden nicht zu Datum oder Zeit")
    func falsePositives() {
        let result = parse("## 18.01.2027\n- do the reading\n- Kapitel 3 lesen")
        #expect(result.items.map(\.title) == ["do the reading", "Kapitel 3 lesen"])
        #expect(result.items[0].day == "2027-01-18")
    }
}
