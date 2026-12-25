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

    @Test("Edelsteine werden beim Erreichen des Ziels verdient")
    func earning() {
        let artifact = Artifact.all.first { $0.id == "streak-7" }!
        #expect(!artifact.isEarned(by: RewardStats(bestStreak: 6)))
        #expect(artifact.isEarned(by: RewardStats(bestStreak: 7)))
        #expect(artifact.requirement == "7 Tage Serie")
    }

    @Test("Keine doppelten IDs, jeder Stein hat sein eigenes Bild")
    func catalog() {
        #expect(Set(Artifact.all.map(\.id)).count == Artifact.all.count)
        #expect(Set(Artifact.all.map(\.gem)).count == Artifact.all.count)
        #expect(Artifact.all.allSatisfy { !$0.fact.isEmpty })
        #expect(Artifact.all.last?.rarity == .legendary)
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

    private func item(_ rarity: CardRarity = .common) -> Collectible {
        Collectible(ownerID: Fixture.userA, kind: .card, title: "Fjord", imageID: UUID(), rarity: rarity, number: 1, now: Fixture.t0)
    }

    @Test("Jede Lernwoche bringt ein Päckchen, eines gibt es zum Start")
    func packCounting() {
        #expect(CardPacks.earned(studyWeeks: 0) == 1)
        #expect(CardPacks.earned(studyWeeks: 4) == 5)
        #expect(CardPacks.nextPack(earned: 3, opened: [0, 2]) == 1)
        #expect(CardPacks.nextPack(earned: 2, opened: [0, 1]) == nil)
        #expect(CardPacks.available(earned: 5, opened: [0, 3]) == 3)
    }

    @Test("Ein Päckchen hat drei Karten und ändert sich nicht beim neu Öffnen")
    func packIsFixed() {
        let items = (0..<20).map { _ in item() }
        let first = CardPacks.draw(packNumber: 7, from: items)
        #expect(first.count == CardPacks.cardsPerPack)
        #expect(first.map(\.id) == CardPacks.draw(packNumber: 7, from: items.reversed()).map(\.id))
    }

    @Test("Dieselbe Karte kann man mehrmals ziehen")
    func duplicates() {
        let items = (0..<5).map { _ in item() }
        let drawn = (0..<100).flatMap { CardPacks.draw(packNumber: $0, from: items) }.map(\.id)
        #expect(Set(drawn).count < drawn.count)
        #expect(Set(drawn).count == items.count) // und mit der Zeit jede
    }

    @Test("Legendäres ist viel seltener als Gewöhnliches")
    func rarityOdds() {
        let items = [item(.common), item(.common), item(.rare), item(.epic), item(.legendary)]
        let drawn = (0..<3000).flatMap { CardPacks.draw(packNumber: $0, from: items) }
        func count(_ rarity: CardRarity) -> Int { drawn.filter { $0.rarity == rarity }.count }
        #expect(count(.legendary) > 0)
        #expect(count(.legendary) < count(.epic))
        #expect(count(.epic) < count(.rare))
        #expect(count(.epic) < count(.common))
    }

    @Test("Die letzte Karte ist mindestens selten, wenn es solche gibt")
    func guaranteedSlot() {
        let items = [item(.common), item(.common), item(.rare)]
        for pack in 0..<50 {
            #expect(CardPacks.draw(packNumber: pack, from: items)[2].rarity >= .rare)
        }
    }

    @Test("Nur gewöhnliche oder gar keine Karten: kein Absturz")
    func edgeCases() {
        #expect(CardPacks.draw(packNumber: 0, from: []).isEmpty)
        #expect(CardPacks.draw(packNumber: 0, from: [item()]).count == 3)
    }

    @Test("Zwei Geräte, dasselbe Päckchen: dieselben IDs, keine doppelten Karten")
    func drawIDs() {
        let a = CardDraw.id(ownerID: Fixture.userA, packNumber: 3, slot: 1)
        #expect(a == CardDraw.id(ownerID: Fixture.userA, packNumber: 3, slot: 1))
        #expect(a != CardDraw.id(ownerID: Fixture.userA, packNumber: 3, slot: 2))
        #expect(a != CardDraw.id(ownerID: Fixture.userA, packNumber: 4, slot: 1))
    }

    @Test("Veröffentlichen: neu nie automatisch, Spalte geht zum Server, alte Stücke bleiben privat")
    func publishing() throws {
        var card = item()
        #expect(!card.isPublished)
        #expect(try Fixture.jsonObject(card)["published"] as? Bool == false)
        card.isPublished = true
        #expect(try Fixture.jsonObject(card)["published"] as? Bool == true)

        let data = try JSONEncoder().encode(item())
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["published"] = nil
        let old = try JSONDecoder().decode(Collectible.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(!old.isPublished)
    }

    @Test("Katalog-Bild kommt aus dem Ordner des Besitzers und wird nie selbst hochgeladen")
    func sharedImage() async throws {
        let blobs = InMemoryBlobStore()
        let folder = { FileManager.default.temporaryDirectory.appendingPathComponent("ink-shared-\(UUID().uuidString)") }
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2])

        let publisher = ImageAssetStore(blobs: blobs, ownerID: Fixture.userA, directory: folder())
        let id = try await publisher.add(png)
        _ = await publisher.uploadPending()

        let other = ImageAssetStore(blobs: blobs, ownerID: Fixture.userB, directory: folder())
        #expect(try await other.fetch(id) == false) // ohne Katalog-Eintrag nichts zu finden
        await other.setSharedOwners([id: Fixture.userA])
        #expect(try await other.fetch(id))
        #expect(await other.uploadPending().uploaded == 0)
        let copy = StoragePath.image(ownerID: Fixture.userB, imageID: id, fileExtension: "png")
        #expect(await blobs.data(at: copy) == nil)
    }

    @Test("Stücke von vor den Päckchen bleiben lesbar")
    func oldCollectible() throws {
        let data = try JSONEncoder().encode(item(.epic))
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["rarity"] = nil
        object["number"] = nil
        let decoded = try JSONDecoder().decode(Collectible.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.rarity == .common)
        #expect(decoded.number == 0)
    }

    @Test("Neue Datensätze nutzen die Spaltennamen")
    func columns() throws {
        let json = try Fixture.jsonObject(item())
        #expect(json["kind"] as? String == "card")
        #expect(json["image_id"] is String)
        #expect(json["unlocked_at"] is NSNull)
        #expect(json["rarity"] as? String == "common")
        #expect(json["number"] as? Int == 1)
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

@Suite("Fokus-Missionen")
struct FocusMissionTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func mission() -> FocusMission {
        FocusMission(title: "Bio", duration: 1500, startedAt: start)
    }

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    @Test("Die Uhr läuft und die Mission endet pünktlich")
    func completes() {
        var m = mission()
        #expect(m.remaining(at: at(500)) == 1000)
        m.update(at: at(1499))
        #expect(m.status == .flying)
        m.update(at: at(1500))
        #expect(m.status == .completed)
        #expect(m.minutes == 25)
    }

    @Test("Countdown: Vor dem Start zählt nichts")
    func countdown() {
        let m = FocusMission(title: "Bio", duration: 60, startedAt: start)
        #expect(m.isCountingDown(at: at(-2)))
        #expect(m.focused(at: at(-2)) == 0)
        #expect(!m.isCountingDown(at: at(1)))
    }

    @Test("Kurz weg kostet nichts")
    func grace() {
        var m = mission()
        m.leave(at: at(100))
        m.comeBack(at: at(108))
        #expect(m.fuel == 1)
        #expect(m.focused(at: at(200)) == 200)
    }

    @Test("Lange weg kostet Treibstoff, und die Zeit zählt nicht")
    func losesFuel() {
        var m = mission()
        m.leave(at: at(100))
        #expect(m.focused(at: at(150)) == 100) // steht, solange man weg ist
        m.comeBack(at: at(260))
        #expect(m.status == .flying)
        #expect(abs(m.fuel - 0.5) < 0.0001)
        #expect(m.focused(at: at(300)) == 140)
    }

    @Test("Leerer Tank: Rakete bleibt stehen und lässt sich retten")
    func lostAndRescued() {
        var m = mission()
        m.leave(at: at(100))
        m.comeBack(at: at(1000))
        #expect(m.status == .lost)
        #expect(m.fuel == 0)
        #expect(m.focused(at: at(5000)) == 100)
        m.rescue(at: at(5000))
        #expect(m.status == .flying)
        #expect(m.fuel == FocusMission.rescueFuel)
        #expect(m.focused(at: at(5060)) == 160)
    }

    @Test("Gesperrtes Gerät zählt weiter als Fokus")
    func locked() {
        var m = mission()
        m.leave(at: at(100))
        m.comeBack(at: at(700), lockedAt: at(102))
        #expect(m.fuel == 1)
        #expect(m.focused(at: at(700)) == 700)
    }

    @Test("Eine Sperre vor dem Verlassen zählt nicht")
    func oldLockIgnored() {
        var m = mission()
        m.leave(at: at(100))
        m.comeBack(at: at(400), lockedAt: at(50))
        #expect(m.fuel < 1)
    }

    @Test("Mission übersteht einen Neustart der App")
    func persists() throws {
        var m = mission()
        m.leave(at: at(100))
        let data = try JSONEncoder().encode(m)
        let decoded = try JSONDecoder().decode(FocusMission.self, from: data)
        #expect(decoded == m)
    }

    @Test("Kurze Missionen zählen nicht als Lerntag")
    func shortMission() {
        #expect(!FocusMission(title: "x", duration: 120, startedAt: start).countsAsLearningDay)
        #expect(FocusMission(title: "x", duration: 900, startedAt: start).countsAsLearningDay)
    }

    @Test("Missionen zählen als Lerntag, alte Tage lassen sich lesen")
    func learningDay() throws {
        var day = StudyDayRecord(ownerID: UUID(), day: "2026-12-25")
        #expect(!day.isLearningDay)
        day.missions = 1
        day.focusMinutes = 25
        #expect(day.isLearningDay)
        let again = try JSONDecoder.syncTest.decode(StudyDayRecord.self, from: JSONEncoder.syncTest.encode(day))
        #expect(again.missions == 1 && again.focusMinutes == 25)
    }
}

private extension JSONDecoder {
    static var syncTest: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

private extension JSONEncoder {
    static var syncTest: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}
