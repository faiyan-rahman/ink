import Foundation
import InkCore
import InkSync
import Observation

/// Die Daten der Lernwerkzeuge. Wie die Bibliothek: zuerst auf dem Gerät, dann im
/// Hintergrund mit dem Server abgeglichen.
@MainActor
@Observable
final class StudyModel {
    private(set) var decks: [Deck] = []
    private(set) var cards: [Card] = []
    private(set) var tasks: [StudyTask] = []
    private(set) var habits: [Habit] = []
    /// Habit-ID → abgehakte Tage.
    private(set) var checks: [UUID: Set<String>] = [:]
    private(set) var events: [CalendarEvent] = []
    private(set) var links: [KnowledgeLink] = []
    private(set) var collectibles: [Collectible] = []
    private(set) var studyDays: [StudyDayRecord] = []
    /// Zählt hoch, sobald ein Tag perfekt wird: Dafür gibt es eine Supernova.
    private(set) var perfectDayTick = 0
    private(set) var draws: [CardDraw] = []
    /// Nur Admins bestimmen, was es zu sammeln gibt.
    var isAppAdmin = false
    private(set) var lastError: String?

    @ObservationIgnored var onChange: (@MainActor () -> Void)?
    /// Sammelstücke haben sich geändert (auch die von anderen veröffentlichten).
    @ObservationIgnored var onCollectiblesChange: (@MainActor ([Collectible]) -> Void)?

    let userID: UUID
    private let deckStore: FileSyncStore<Deck>
    private let cardStore: FileSyncStore<Card>
    private let taskStore: FileSyncStore<StudyTask>
    private let habitStore: FileSyncStore<Habit>
    private let checkStore: FileSyncStore<HabitCheck>
    private let eventStore: FileSyncStore<CalendarEvent>
    private let linkStore: FileSyncStore<KnowledgeLink>
    private let collectibleStore: FileSyncStore<Collectible>
    private let dayStore: FileSyncStore<StudyDayRecord>
    private let drawStore: FileSyncStore<CardDraw>
    private let deckEngine: SyncEngine<Deck>
    private let cardEngine: SyncEngine<Card>
    private let taskEngine: SyncEngine<StudyTask>
    private let habitEngine: SyncEngine<Habit>
    private let checkEngine: SyncEngine<HabitCheck>
    private let eventEngine: SyncEngine<CalendarEvent>
    private let linkEngine: SyncEngine<KnowledgeLink>
    private let collectibleEngine: SyncEngine<Collectible>
    private let dayEngine: SyncEngine<StudyDayRecord>
    private let drawEngine: SyncEngine<CardDraw>
    @ObservationIgnored private var observers: [Task<Void, Never>] = []

    init(backend: Backend, userID: UUID, directory: URL) {
        self.userID = userID
        deckStore = FileSyncStore(fileURL: directory.appending(path: "decks.json"))
        cardStore = FileSyncStore(fileURL: directory.appending(path: "cards.json"))
        taskStore = FileSyncStore(fileURL: directory.appending(path: "study_tasks.json"))
        habitStore = FileSyncStore(fileURL: directory.appending(path: "habits.json"))
        checkStore = FileSyncStore(fileURL: directory.appending(path: "habit_checks.json"))
        eventStore = FileSyncStore(fileURL: directory.appending(path: "calendar_events.json"))
        linkStore = FileSyncStore(fileURL: directory.appending(path: "knowledge_links.json"))
        collectibleStore = FileSyncStore(fileURL: directory.appending(path: "collectibles.json"))
        dayStore = FileSyncStore(fileURL: directory.appending(path: "study_days.json"))
        drawStore = FileSyncStore(fileURL: directory.appending(path: "card_draws.json"))
        drawEngine = SyncEngine(store: drawStore, remote: SupabaseRemoteTable<CardDraw>(backend: backend))
        collectibleEngine = SyncEngine(store: collectibleStore, remote: SupabaseRemoteTable<Collectible>(backend: backend))
        dayEngine = SyncEngine(store: dayStore, remote: SupabaseRemoteTable<StudyDayRecord>(backend: backend))
        eventEngine = SyncEngine(store: eventStore, remote: SupabaseRemoteTable<CalendarEvent>(backend: backend))
        linkEngine = SyncEngine(store: linkStore, remote: SupabaseRemoteTable<KnowledgeLink>(backend: backend))
        deckEngine = SyncEngine(store: deckStore, remote: SupabaseRemoteTable<Deck>(backend: backend))
        cardEngine = SyncEngine(store: cardStore, remote: SupabaseRemoteTable<Card>(backend: backend))
        taskEngine = SyncEngine(store: taskStore, remote: SupabaseRemoteTable<StudyTask>(backend: backend))
        habitEngine = SyncEngine(store: habitStore, remote: SupabaseRemoteTable<Habit>(backend: backend))
        checkEngine = SyncEngine(store: checkStore, remote: SupabaseRemoteTable<HabitCheck>(backend: backend))
    }

    func start() {
        guard observers.isEmpty else { return }
        observers.append(Task { [weak self, collectibleStore] in
            for await entries in collectibleStore.observe() {
                let live = entries.map(\.record).filter { !$0.isDeleted }.sorted { $0.number < $1.number }
                self?.collectibles = live
                self?.onCollectiblesChange?(live)
            }
        })
        observers.append(Task { [weak self, drawStore] in
            for await entries in drawStore.observe() {
                self?.draws = entries.map(\.record).filter { !$0.isDeleted }
            }
        })
        observers.append(Task { [weak self, dayStore] in
            for await entries in dayStore.observe() {
                self?.studyDays = entries.map(\.record).filter { !$0.isDeleted }
            }
        })
        observers.append(Task { [weak self, eventStore] in
            for await entries in eventStore.observe() {
                let live = entries.map(\.record).filter { !$0.isDeleted }.sorted { $0.startsAt < $1.startsAt }
                self?.events = live
                Reminders.reschedule(events: live)
            }
        })
        observers.append(Task { [weak self, linkStore] in
            for await entries in linkStore.observe() {
                self?.links = entries.map(\.record).filter { !$0.isDeleted }
            }
        })
        observers.append(Task { [weak self, deckStore] in
            for await entries in deckStore.observe() {
                self?.decks = entries.map(\.record).filter { !$0.isDeleted }.sorted { $0.sortIndex < $1.sortIndex }
            }
        })
        observers.append(Task { [weak self, cardStore] in
            for await entries in cardStore.observe() {
                self?.cards = entries.map(\.record).filter { !$0.isDeleted }.sorted { $0.createdAt < $1.createdAt }
            }
        })
        observers.append(Task { [weak self, taskStore] in
            for await entries in taskStore.observe() {
                self?.tasks = entries.map(\.record).filter { !$0.isDeleted }.sorted { $0.createdAt < $1.createdAt }
            }
        })
        observers.append(Task { [weak self, habitStore] in
            for await entries in habitStore.observe() {
                self?.habits = entries.map(\.record).filter { !$0.isDeleted }.sorted { $0.sortIndex < $1.sortIndex }
            }
        })
        observers.append(Task { [weak self, checkStore] in
            for await entries in checkStore.observe() {
                var grouped: [UUID: Set<String>] = [:]
                for check in entries.map(\.record) where !check.isDeleted {
                    grouped[check.habitID, default: []].insert(check.day)
                }
                self?.checks = grouped
            }
        })
    }

    /// Ergebnis: so viele Änderungen gingen an den Server.
    func sync() async -> Int {
        do {
            // Reihenfolge wichtig: Karten verweisen auf Stapel, Haken auf Gewohnheiten.
            let reports = [
                try await deckEngine.sync(),
                try await cardEngine.sync(),
                try await taskEngine.sync(),
                try await habitEngine.sync(),
                try await checkEngine.sync(),
                try await eventEngine.sync(),
                try await linkEngine.sync(),
                try await collectibleEngine.sync(),
                try await dayEngine.sync(),
                try await drawEngine.sync(),
            ]
            lastError = reports.flatMap { Array($0.failures.values) }.first
            return reports.reduce(0) { $0 + $1.pushed }
        } catch {
            lastError = error.localizedDescription
            return 0
        }
    }

    private func save<R: SyncableRecord>(_ record: R, in store: FileSyncStore<R>) {
        Task {
            do {
                try await store.saveLocal(record)
                onChange?()
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    private static func cleaned(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Lernkarten

    func cards(in deckID: UUID) -> [Card] {
        cards.filter { $0.deckID == deckID }
    }

    func dueCards(in deckID: UUID?, now: Date = Date()) -> [Card] {
        cards
            .filter { (deckID == nil || $0.deckID == deckID) && $0.dueAt <= now }
            .sorted { $0.dueAt < $1.dueAt }
    }

    var dueCount: Int { dueCards(in: nil).count }

    @discardableResult
    func createDeck(name: String) -> Deck {
        let cleaned = Self.cleaned(name)
        let deck = Deck(
            ownerID: userID,
            name: String((cleaned.isEmpty ? "Neuer Stapel" : cleaned).prefix(200)),
            sortIndex: SortIndex.between(decks.map(\.sortIndex).max(), nil))
        decks.append(deck) // sofort wählbar
        save(deck, in: deckStore)
        return deck
    }

    func delete(_ deck: Deck) {
        var deleted = deck
        deleted.softDelete()
        for card in cards(in: deck.id) { delete(card) }
        save(deleted, in: deckStore)
    }

    func createCard(deckID: UUID, frontText: String, backText: String, frontImageID: UUID?, backImageID: UUID?) {
        let card = Card(
            ownerID: userID,
            deckID: deckID,
            frontText: Self.cleaned(frontText),
            backText: Self.cleaned(backText),
            frontImageID: frontImageID,
            backImageID: backImageID)
        save(card, in: cardStore)
    }

    func update(_ card: Card, frontText: String, backText: String, frontImageID: UUID?, backImageID: UUID?) {
        var updated = card
        updated.frontText = Self.cleaned(frontText)
        updated.backText = Self.cleaned(backText)
        updated.frontImageID = frontImageID
        updated.backImageID = backImageID
        updated.touch()
        save(updated, in: cardStore)
    }

    func delete(_ card: Card) {
        var deleted = card
        deleted.softDelete()
        save(deleted, in: cardStore)
    }

    /// Bewertung speichern und die Karte für später einplanen.
    @discardableResult
    func review(_ card: Card, rating: CardScheduler.Rating) -> Card {
        var next = CardScheduler.reviewed(card, rating: rating)
        next.touch()
        save(next, in: cardStore)
        if rating != .again { countReview() }
        return next
    }

    /// Heute gelernte Karten, auf allen Geräten zusammen.
    var reviewsToday: Int {
        let today = StudyDay.string(from: Date())
        return studyDays.first { $0.day == today }?.reviews ?? 0
    }

    private func countReview() {
        let today = StudyDay.string(from: Date())
        // Sofort sichtbar, auch bevor der Speicher sich meldet.
        var record = studyDays.first { $0.day == today } ?? StudyDayRecord(ownerID: userID, day: today)
        record.reviews += 1
        record.touch()
        studyDays.removeAll { $0.day == today }
        studyDays.append(record)
        save(record, in: dayStore)
    }

    // MARK: Fokus-Missionen

    var missionsTotal: Int { studyDays.reduce(0) { $0 + $1.missions } }
    var focusMinutesTotal: Int { studyDays.reduce(0) { $0 + $1.focusMinutes } }

    /// Eine geschaffte Mission eintragen.
    func recordMission(_ mission: FocusMission) {
        let today = StudyDay.string(from: Date())
        var record = studyDays.first { $0.day == today } ?? StudyDayRecord(ownerID: userID, day: today)
        record.focusMinutes += mission.minutes
        if mission.countsAsLearningDay { record.missions += 1 }
        record.touch()
        studyDays.removeAll { $0.day == today }
        studyDays.append(record)
        save(record, in: dayStore)
    }

    // MARK: Belohnungen

    /// Tage mit gelernten Karten, einer Mission oder allen Gewohnheiten geschafft.
    var learningDays: Set<String> {
        var days = Set(studyDays.filter(\.isLearningDay).map(\.day))
        let tracked = trackedHabits
        for day in Set(checks.values.flatMap { $0 }) where HabitYear.fraction(day: day, habits: tracked, checks: checks) == 1 {
            days.insert(day)
        }
        return days
    }

    var rewardStats: RewardStats {
        let tracked = trackedHabits
        let checkedDays = Set(checks.values.flatMap { $0 })
        return RewardStats(
            bestStreak: checks.values.map { StudyDay.longestStreak(checked: $0) }.max() ?? 0,
            perfectDays: checkedDays.filter { HabitYear.fraction(day: $0, habits: tracked, checks: checks) == 1 }.count,
            reviews: studyDays.reduce(0) { $0 + $1.reviews },
            studyWeeks: StudyWeeks.completed(days: learningDays))
    }

    // MARK: Kartenpäckchen

    /// Was man im Album sieht.
    var visibleCollectibles: [Collectible] {
        CollectibleCatalog.visible(collectibles, isAdmin: isAppAdmin, userID: userID)
    }

    /// Was aus Päckchen kommen kann.
    var drawableCollectibles: [Collectible] {
        CollectibleCatalog.drawable(collectibles)
    }

    private var openedPacks: Set<Int> { Set(draws.map(\.packNumber)) }

    private var earnedPacks: Int { CardPacks.earned(studyWeeks: rewardStats.studyWeeks) }

    var availablePacks: Int {
        CardPacks.available(earned: earnedPacks, opened: openedPacks)
    }

    /// Wie oft man eine Karte besitzt.
    func copies(of item: Collectible) -> Int {
        let drawn = draws.filter { $0.collectibleID == item.id }.count
        // Stücke, die vor den Päckchen freigeschaltet wurden, zählen als Besitz.
        return drawn + (item.unlockedAt == nil ? 0 : 1)
    }

    /// Nächstes Päckchen öffnen: Die Karten gehören sofort dir, auch wenn die App
    /// beim Aufdecken geschlossen wird.
    func openNextPack() -> [PackCard] {
        guard let pack = CardPacks.nextPack(earned: earnedPacks, opened: openedPacks), !drawableCollectibles.isEmpty else { return [] }
        let drawn = CardPacks.draw(packNumber: pack, from: drawableCollectibles)
        var result: [PackCard] = []
        for (slot, item) in drawn.enumerated() {
            // Bereits gezogene Karten dieses Päckchens zählen mit: `draws` wächst in der Schleife.
            result.append(PackCard(item: item, copyNumber: copies(of: item) + 1))
            let draw = CardDraw(ownerID: userID, collectibleID: item.id, packNumber: pack, slot: slot)
            draws.append(draw) // sofort zählen
            save(draw, in: drawStore)
        }
        return result
    }

    /// Stücke von vor den Päckchen haben noch keine Nummer.
    func assignMissingNumbers() {
        guard isAppAdmin else { return } // andere dürfen Sammelstücke nicht ändern
        var next = (collectibles.map(\.number).max() ?? 0) + 1
        // Fremde Stücke aus dem Katalog darf man nicht ändern.
        for index in collectibles.indices where collectibles[index].number == 0 && isMine(collectibles[index]) {
            collectibles[index].number = next
            collectibles[index].touch()
            save(collectibles[index], in: collectibleStore)
            next += 1
        }
    }

    /// Nur Admins ändern ihre Stücke, alle anderen sammeln nur.
    func isMine(_ item: Collectible) -> Bool {
        isAppAdmin && item.ownerID == userID
    }

    /// Für alle freigeben. Die Datenbank lehnt das ab, wenn man kein Admin ist.
    func publish(_ items: [Collectible]) {
        for item in items where isMine(item) && !item.isPublished {
            var updated = item
            updated.isPublished = true
            updated.touch()
            if let index = collectibles.firstIndex(where: { $0.id == item.id }) { collectibles[index] = updated }
            save(updated, in: collectibleStore)
        }
    }

    func addCollectible(kind: Collectible.Kind, title: String, imageID: UUID, rarity: CardRarity, isPublished: Bool) {
        let cleaned = Self.cleaned(title)
        let item = Collectible(
            ownerID: userID,
            kind: kind,
            title: String((cleaned.isEmpty ? "Ohne Titel" : cleaned).prefix(200)),
            imageID: imageID,
            rarity: rarity,
            number: (collectibles.map(\.number).max() ?? 0) + 1,
            isPublished: isPublished)
        collectibles.append(item)
        save(item, in: collectibleStore)
    }

    func update(_ item: Collectible, title: String, rarity: CardRarity) {
        var updated = item
        let cleaned = Self.cleaned(title)
        if !cleaned.isEmpty { updated.title = String(cleaned.prefix(200)) }
        updated.rarity = rarity
        updated.touch()
        if let index = collectibles.firstIndex(where: { $0.id == item.id }) { collectibles[index] = updated }
        save(updated, in: collectibleStore)
    }

    func delete(_ item: Collectible) {
        var deleted = item
        deleted.softDelete()
        collectibles.removeAll { $0.id == item.id }
        save(deleted, in: collectibleStore)
    }

    // MARK: Lernplan

    var upcomingEvents: [CalendarEvent] {
        let now = Date()
        return events.filter { $0.endsAt >= now }
    }

    var nextExam: CalendarEvent? {
        upcomingEvents.first(where: \.isExam)
    }

    func events(on day: Date) -> [CalendarEvent] {
        events.filter { Calendar.current.isDate($0.startsAt, inSameDayAs: day) }
    }

    func saveEvent(existing: CalendarEvent?, title: String, start: Date, minutes: Int, isExam: Bool) {
        let end = start.addingTimeInterval(Double(minutes) * 60)
        let color = isExam ? CalendarEvent.examColor : nil
        var event = existing ?? CalendarEvent(ownerID: userID, title: title, startsAt: start, endsAt: end)
        event.title = String(Self.cleaned(title).prefix(300))
        event.startsAt = start
        event.endsAt = end
        event.color = color
        event.touch()
        save(event, in: eventStore)
    }

    func delete(_ event: CalendarEvent) {
        var deleted = event
        deleted.softDelete()
        save(deleted, in: eventStore)
    }

    /// Ausgewählte Einträge aus einem importierten Plan übernehmen.
    func importPlan(_ items: [PlanImporter.Item]) {
        for item in items {
            if let start = item.start {
                saveEvent(existing: nil, title: item.title, start: start, minutes: item.minutes, isExam: item.isExam)
            } else {
                addTask(title: item.title, dueDay: item.day)
            }
        }
    }

    // MARK: Wissenskarte

    /// Verbindung ziehen, oder eine vorhandene wieder entfernen.
    func toggleLink(from a: UUID, to b: UUID) {
        let store = linkStore, userID = userID
        Task {
            do {
                let id = KnowledgeLink.id(a, b)
                var link = await store.entry(id: id)?.record ?? KnowledgeLink(ownerID: userID, fromID: a, toID: b)
                let isActive = await store.entry(id: id).map { !$0.record.isDeleted } ?? false
                if isActive {
                    link.softDelete()
                } else {
                    link.restore()
                }
                try await store.saveLocal(link)
                onChange?()
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    // MARK: Tagesaufgaben

    var todayTasks: [StudyTask] {
        let today = StudyDay.string(from: Date())
        // Offene zuerst, damit Erledigtes nach unten wandert.
        let all = tasks.filter { $0.isForToday(today: today) }
        return all.filter { !$0.isCompleted } + all.filter(\.isCompleted)
    }

    var upcomingTasks: [StudyTask] {
        let today = StudyDay.string(from: Date())
        return tasks
            .filter { !$0.isCompleted && ($0.dueDay ?? "") > today }
            .sorted { ($0.dueDay ?? "") < ($1.dueDay ?? "") }
    }

    func addTask(title: String, dueDay: String?) {
        let cleaned = Self.cleaned(title)
        guard !cleaned.isEmpty else { return }
        save(StudyTask(ownerID: userID, title: String(cleaned.prefix(500)), dueDay: dueDay), in: taskStore)
    }

    func setCompleted(_ completed: Bool, task: StudyTask) {
        var updated = task
        updated.completedAt = completed ? Date() : nil
        updated.touch()
        save(updated, in: taskStore)
    }

    func delete(_ task: StudyTask) {
        var deleted = task
        deleted.softDelete()
        save(deleted, in: taskStore)
    }

    // MARK: Gewohnheiten

    func addHabit(name: String) {
        let cleaned = Self.cleaned(name)
        guard !cleaned.isEmpty else { return }
        let habit = Habit(
            ownerID: userID,
            name: String(cleaned.prefix(200)),
            sortIndex: SortIndex.between(habits.map(\.sortIndex).max(), nil))
        save(habit, in: habitStore)
    }

    func delete(_ habit: Habit) {
        var deleted = habit
        deleted.softDelete()
        save(deleted, in: habitStore)
    }

    /// Für das Jahresbild: Jede Gewohnheit zählt ab dem Tag, an dem sie angelegt wurde.
    var trackedHabits: [HabitYear.Tracked] {
        habits.map { HabitYear.Tracked(id: $0.id, startDay: StudyDay.string(from: $0.createdAt)) }
    }

    func isChecked(_ habit: Habit, day: String) -> Bool {
        checks[habit.id]?.contains(day) ?? false
    }

    func streak(of habit: Habit) -> Int {
        StudyDay.streak(checked: checks[habit.id] ?? [])
    }

    func toggle(_ habit: Habit, day: String) {
        let wasChecked = isChecked(habit, day: day)
        // Sofort sichtbar, auch bevor der Speicher sich meldet.
        if wasChecked {
            checks[habit.id]?.remove(day)
        } else {
            checks[habit.id, default: []].insert(day)
            if HabitYear.fraction(day: day, habits: trackedHabits, checks: checks) == 1 {
                perfectDayTick += 1
            }
        }
        let store = checkStore, userID = userID
        Task {
            do {
                let id = HabitCheck.id(habitID: habit.id, day: day)
                var check = await store.entry(id: id)?.record
                    ?? HabitCheck(ownerID: userID, habitID: habit.id, day: day)
                if wasChecked {
                    check.softDelete()
                } else {
                    check.restore()
                    check.touch()
                }
                try await store.saveLocal(check)
                onChange?()
            } catch {
                lastError = error.localizedDescription
            }
        }
    }
}
