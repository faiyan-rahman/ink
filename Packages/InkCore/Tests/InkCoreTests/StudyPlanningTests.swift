import Foundation
import Testing
@testable import InkCore

@Suite("Jahresbild, Erinnerungen, Wissenskarte")
struct StudyPlanningTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    @Test("Anteil: geschaffte durch vorhandene Gewohnheiten")
    func fractions() {
        let a = UUID(), b = UUID()
        let habits = [HabitYear.Tracked(id: a, startDay: "2027-01-01"), .init(id: b, startDay: "2027-01-01")]
        #expect(HabitYear.fraction(day: "2027-01-05", habits: habits, checks: [:]) == 0)
        #expect(HabitYear.fraction(day: "2027-01-05", habits: habits, checks: [a: ["2027-01-05"]]) == 0.5)
        #expect(HabitYear.fraction(day: "2027-01-05", habits: habits, checks: [a: ["2027-01-05"], b: ["2027-01-05"]]) == 1)
    }

    @Test("Eine neue Gewohnheit macht frühere Tage nicht schlechter")
    func newHabitKeepsPast() {
        let old = UUID(), new = UUID()
        let habits = [HabitYear.Tracked(id: old, startDay: "2027-01-01"), .init(id: new, startDay: "2027-03-01")]
        #expect(HabitYear.fraction(day: "2027-02-01", habits: habits, checks: [old: ["2027-02-01"]]) == 1)
        #expect(HabitYear.fraction(day: "2027-03-02", habits: habits, checks: [old: ["2027-03-02"]]) == 0.5)
        #expect(HabitYear.fraction(day: "2026-12-31", habits: habits, checks: [:]) == nil)
    }

    @Test("Nachträglich abgehakt zählt auch vor dem Anlegen")
    func backfilled() {
        let id = UUID()
        let habits = [HabitYear.Tracked(id: id, startDay: "2027-03-01")]
        #expect(HabitYear.fraction(day: "2027-01-10", habits: habits, checks: [id: ["2027-01-10"]]) == 1)
    }

    @Test("Farbstufen")
    func levels() {
        #expect(HabitYear.level(nil) == 0)
        #expect(HabitYear.level(0) == 0)
        #expect(HabitYear.level(0.25) == 1)
        #expect(HabitYear.level(0.5) == 2)
        #expect(HabitYear.level(0.75) == 3)
        #expect(HabitYear.level(1) == 4)
    }

    @Test("Monate haben die richtigen Tage, auch im Schaltjahr")
    func months() {
        #expect(HabitYear.days(year: 2027, month: 1, calendar: calendar).count == 31)
        #expect(HabitYear.days(year: 2027, month: 2, calendar: calendar).count == 28)
        #expect(HabitYear.days(year: 2028, month: 2, calendar: calendar).count == 29)
        #expect(HabitYear.days(year: 2027, month: 2, calendar: calendar).first == "2027-02-01")
    }

    @Test("Perfekte Tage zählen nur, wenn alles geschafft ist")
    func perfect() {
        let a = UUID(), b = UUID()
        let habits = [HabitYear.Tracked(id: a, startDay: "2027-01-01"), .init(id: b, startDay: "2027-01-01")]
        let checks: [UUID: Set<String>] = [a: ["2027-01-02", "2027-01-03"], b: ["2027-01-03"]]
        #expect(HabitYear.perfectDays(year: 2027, habits: habits, checks: checks, calendar: calendar) == 1)
    }

    private func event(_ title: String, at seconds: TimeInterval) -> CalendarEvent {
        CalendarEvent(ownerID: Fixture.userA, title: title, startsAt: Fixture.t(seconds), endsAt: Fixture.t(seconds + 3600), now: Fixture.t0)
    }

    @Test("Erinnerungen: rechtzeitig vorher, nur Zukünftiges, nächstes zuerst")
    func reminders() {
        var deleted = event("weg", at: 7200)
        deleted.softDelete()
        let triggers = ReminderPlan.triggers(
            events: [event("später", at: 7200), event("bald", at: 3600), event("vorbei", at: -10), event("zu knapp", at: 300), deleted],
            leadMinutes: 10,
            now: Fixture.t0)
        #expect(triggers.map(\.title) == ["bald", "später"])
        #expect(triggers[0].fireDate == Fixture.t(3000))
    }

    @Test("Erinnerungen bleiben unter der Grenze von iOS")
    func reminderLimit() {
        let many = (1...100).map { event("x", at: Double($0) * 3600) }
        #expect(ReminderPlan.triggers(events: many, leadMinutes: 0, now: Fixture.t0).count == ReminderPlan.maximumEvents)
    }

    @Test("Verbindung hat in beide Richtungen dieselbe ID")
    func linkID() {
        let a = UUID(), b = UUID()
        #expect(KnowledgeLink.id(a, b) == KnowledgeLink.id(b, a))
        #expect(KnowledgeLink.id(a, b) != KnowledgeLink.id(a, UUID()))
    }

    private func makeGraph() -> (KnowledgeGraph, Folder, Notebook, Deck) {
        let folder = Folder(ownerID: Fixture.userA, name: "Uni", now: Fixture.t0)
        let notebook = Notebook(ownerID: Fixture.userA, folderID: folder.id, title: "Mathe", now: Fixture.t0)
        var chapter = Page(ownerID: Fixture.userA, notebookID: notebook.id, now: Fixture.t0)
        chapter.sectionTitle = "Integrale"
        let plain = Page(ownerID: Fixture.userA, notebookID: notebook.id, now: Fixture.t0)
        let deck = Deck(ownerID: Fixture.userA, name: "Karten", now: Fixture.t0)
        let link = KnowledgeLink(ownerID: Fixture.userA, fromID: deck.id, toID: notebook.id, now: Fixture.t0)
        let dead = KnowledgeLink(ownerID: Fixture.userA, fromID: deck.id, toID: UUID(), now: Fixture.t0)
        return (KnowledgeGraph(folders: [folder], notebooks: [notebook], pages: [chapter, plain], decks: [deck], links: [link, dead]), folder, notebook, deck)
    }

    @Test("Netz: Planeten, Notizbücher, Kapitel und Stapel, ohne tote Verbindungen")
    func graphContents() {
        let (graph, folder, notebook, deck) = makeGraph()
        #expect(graph.nodes.count == 4) // Seite ohne Kapitelname zählt nicht
        #expect(graph.edges.contains(.init(from: folder.id, to: notebook.id, isManual: false)))
        #expect(graph.edges.contains(.init(from: deck.id, to: notebook.id, isManual: true)))
        #expect(graph.edges.count == 3)
    }

    @Test("Anordnung: immer gleich, ohne Überlagerung, Verbundene nah beieinander")
    func layout() throws {
        let (graph, folder, notebook, _) = makeGraph()
        let first = graph.layout()
        #expect(first == graph.layout())
        #expect(first.count == graph.nodes.count)
        for point in first.values {
            #expect(point.x.isFinite && point.y.isFinite)
        }
        let a = try #require(first[folder.id]), b = try #require(first[notebook.id])
        #expect(a.distance(to: b) > 10)
        #expect(a.distance(to: b) < 600)
    }

    @Test("Leeres Netz und einzelner Punkt stürzen nicht ab")
    func layoutEdgeCases() {
        let empty = KnowledgeGraph(folders: [], notebooks: [], pages: [], decks: [], links: [])
        #expect(empty.layout().isEmpty)
        let single = KnowledgeGraph(folders: [], notebooks: [], pages: [], decks: [Deck(ownerID: Fixture.userA, name: "x")], links: [])
        #expect(single.layout().count == 1)
    }

    @Test("Datensatz der Verbindung nutzt die Spaltennamen")
    func linkColumns() throws {
        let json = try Fixture.jsonObject(KnowledgeLink(ownerID: Fixture.userA, fromID: UUID(), toID: UUID(), now: Fixture.t0))
        #expect(json["from_id"] is String)
        #expect(json["to_id"] is String)
        #expect(json["deleted_at"] is NSNull)
    }
}
