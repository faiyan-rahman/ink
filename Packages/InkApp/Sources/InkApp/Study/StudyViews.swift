import InkCore
import SwiftUI
import UIKit

extension View {
    /// Runde Kachel des Lernbereichs. Füllt ihre Zelle, damit Reihen gleich hoch sind.
    func studyTile() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(18)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.05), radius: 10, y: 4)
    }
}

/// Lernen: alles auf einen Blick, in gleich großen Kacheln.
struct StudyHomeView: View {
    let model: LibraryModel
    let onSelect: (LibrarySelection) -> Void

    @State private var session: ReviewRequest?
    @State private var openDeck: Deck?
    @State private var showNewDeck = false
    @State private var newDeckName = ""
    @State private var showMissionSetup = false
    @State private var showFlight = false
    @State private var launchAfterSetup = false
    @State private var showPauseSetup = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var study: StudyModel { model.study }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                CosmicHeader(title: "Lernen", subtitle: headerLine, height: 150)
                if sizeClass == .compact {
                    heroTile
                    missionTile
                    pauseTile
                    TodayTasksCard(study: study)
                    planTile
                    habitsTile
                    decksTile
                    shelfTile
                    mapTile
                } else {
                    Grid(horizontalSpacing: 16, verticalSpacing: 16) {
                        GridRow {
                            heroTile
                            TodayTasksCard(study: study)
                        }
                        GridRow {
                            missionTile
                                .gridCellColumns(2)
                        }
                        GridRow {
                            pauseTile
                                .gridCellColumns(2)
                        }
                        GridRow {
                            planTile
                            habitsTile
                        }
                        GridRow {
                            decksTile
                                .gridCellColumns(2)
                        }
                        GridRow {
                            shelfTile
                            mapTile
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showMissionSetup, onDismiss: {
            if launchAfterSetup {
                launchAfterSetup = false
                showFlight = true
            }
        }) {
            MissionSetupSheet(study: study, onLaunch: { launchAfterSetup = true })
        }
        .fullScreenCover(isPresented: $showFlight) {
            MissionFlightView(study: study)
        }
        .sheet(isPresented: $showPauseSetup) {
            PauseSetupSheet(study: study)
        }
        .fullScreenCover(item: $session) { request in
            ReviewSessionView(model: model, cards: request.cards)
        }
        .sheet(item: $openDeck) { deck in
            DeckDetailSheet(model: model, deck: deck)
        }
        .alert("Neuer Stapel", isPresented: $showNewDeck) {
            TextField("Name", text: $newDeckName)
            Button("Anlegen") {
                study.createDeck(name: newDeckName)
                newDeckName = ""
            }
            Button("Abbrechen", role: .cancel) { newDeckName = "" }
        }
    }

    private var headerLine: String {
        let due = study.dueCount
        if due > 0 { return due == 1 ? "1 Karte wartet auf dich" : "\(due) Karten warten auf dich" }
        return "Alles gelernt. Zeit für eine Mission?"
    }

    // MARK: Fokus-Mission

    private var missionTile: some View {
        let control = MissionControl.shared
        let running = control.mission != nil
        return HStack(spacing: 16) {
            if let rocket = SpaceArt.rocket {
                Image(uiImage: rocket)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 84)
                    .modifier(GentleFloat(seed: 2))
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(text: "FOKUS-MISSION")
                Text(running ? "Deine Rakete ist unterwegs" : "Eine Aufgabe, eine Zeit, ein Start")
                    .font(.headline)
                Text(study.missionsTotal == 0
                    ? "Bleib bei der Sache, sonst verliert die Rakete Treibstoff."
                    : "\(study.missionsTotal) geschafft · \(study.focusMinutesTotal) Minuten Fokus")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button {
                if running { showFlight = true } else { showMissionSetup = true }
            } label: {
                Label(running ? "Ansehen" : "Starten", systemImage: running ? "eye.fill" : "flame.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(Esro.indigo)
        }
        .studyTile()
    }

    private var pauseTile: some View {
        Button {
            showPauseSetup = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "wind")
                    .font(.title2)
                    .foregroundStyle(Esro.indigo)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pause vor dem Scrollen").font(.headline)
                    Text("Kurz durchatmen, bevor Instagram oder TikTok aufgehen")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .studyTile()
    }

    // MARK: Jetzt lernen

    private var heroTile: some View {
        let due = study.dueCount
        let reviewed = study.reviewsToday
        let total = due + reviewed
        return VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: "JETZT LERNEN")
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(Esro.indigo.opacity(0.14), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: total == 0 ? 0 : CGFloat(reviewed) / CGFloat(total))
                        .stroke(Esro.indigo, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(due)").font(.system(size: 30, weight: .bold, design: .rounded))
                        Text("fällig").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 4) {
                    Text(heroMessage(due: due)).font(.headline)
                    Text("\(reviewed) heute gelernt · \(study.cards.count) Karten insgesamt")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Button {
                session = ReviewRequest(cards: study.dueCards(in: nil))
            } label: {
                Label("Lernen starten", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Esro.indigo)
            .controlSize(.large)
            .disabled(due == 0)
        }
        .studyTile()
    }

    private func heroMessage(due: Int) -> String {
        if study.cards.isEmpty { return "Lege unten deine erste Karte an" }
        return due == 0 ? "Für heute alles geschafft" : "Deine Karten warten"
    }

    // MARK: Lernplan

    private var planTile: some View {
        let upcoming = Array(study.upcomingEvents.prefix(3))
        return VStack(alignment: .leading, spacing: 12) {
            tileHeader("LERNPLAN", action: "Öffnen") { onSelect(.planner) }
            if let exam = study.nextExam {
                Label(examCountdown(exam), systemImage: "flag.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Esro.visor)
            }
            if upcoming.isEmpty {
                Text("Noch nichts geplant. Trage Lernzeiten und Prüfungen ein.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(upcoming) { event in
                    HStack(spacing: 10) {
                        Text(event.startsAt, format: .dateTime.weekday(.abbreviated).day().hour().minute())
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(event.title).font(.subheadline).lineLimit(1)
                    }
                }
            }
        }
        .studyTile()
    }

    private func examCountdown(_ exam: CalendarEvent) -> String {
        let days = Calendar.current.dateComponents(
            [.day],
            from: Calendar.current.startOfDay(for: Date()),
            to: Calendar.current.startOfDay(for: exam.startsAt)).day ?? 0
        switch days {
        case 0: return "\(exam.title): heute"
        case 1: return "\(exam.title): morgen"
        default: return "\(exam.title): in \(days) Tagen"
        }
    }

    // MARK: Gewohnheiten

    private var habitsTile: some View {
        VStack(alignment: .leading, spacing: 12) {
            tileHeader("GEWOHNHEITEN", action: "Öffnen") { onSelect(.habits) }
            if study.habits.isEmpty {
                Text("Wähle, was du regelmäßig tun willst. Jeder Tag wird ein Punkt im Jahr.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                let today = StudyDay.string(from: Date())
                let done = study.habits.filter { study.isChecked($0, day: today) }.count
                Text("Heute \(done) von \(study.habits.count) geschafft")
                    .font(.headline)
                HabitRecentDots(study: study)
            }
        }
        .studyTile()
    }

    // MARK: Stapel

    private var decksTile: some View {
        VStack(alignment: .leading, spacing: 12) {
            tileHeader("LERNKARTEN", action: "Neuer Stapel") { showNewDeck = true }
            if study.decks.isEmpty {
                Text("Lege einen Stapel an. Karten können Text, Bilder und Zeichnungen enthalten.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
                    ForEach(study.decks) { deck in
                        deckRow(deck)
                    }
                }
            }
        }
        .studyTile()
    }

    private func deckRow(_ deck: Deck) -> some View {
        let due = study.dueCards(in: deck.id)
        return HStack(spacing: 12) {
            Button {
                openDeck = deck
            } label: {
                HStack(spacing: 12) {
                    PlanetView(look: DeckStyle.look(deck.id), animated: false)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(deck.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text("\(study.cards(in: deck.id).count) Karten · \(due.count) fällig")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button("Lernen") {
                session = ReviewRequest(cards: due)
            }
            .buttonStyle(.bordered)
            .tint(Esro.indigo)
            .disabled(due.isEmpty)
        }
        .padding(12)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: Vitrine

    private var shelfTile: some View {
        let stats = study.rewardStats
        let earned = Artifact.all.filter { $0.isEarned(by: stats) }.count
        return Button {
            onSelect(.shelf)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "sparkles")
                    .font(.title)
                    .foregroundStyle(Esro.indigo)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vitrine").font(.headline)
                    Text(study.availablePacks > 0
                        ? "\(study.availablePacks) Kartenpäckchen warten auf dich"
                        : "\(earned) von \(Artifact.all.count) Edelsteinen verdient")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .studyTile()
    }

    // MARK: Wissenskarte

    private var mapTile: some View {
        Button {
            onSelect(.knowledge)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.title)
                    .foregroundStyle(Esro.indigo)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wissenskarte").font(.headline)
                    Text("Alle Planeten, Notizbücher und Kapitel als Netz")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .studyTile()
    }

    private func tileHeader(_ title: String, action: String, perform: @escaping () -> Void) -> some View {
        HStack {
            SectionTitle(text: title)
            Spacer()
            Button(action, action: perform).font(.subheadline)
        }
    }
}

// MARK: - Tagesaufgaben

struct TodayTasksCard: View {
    let study: StudyModel

    @State private var draft = ""
    @State private var dueTomorrow = false
    @State private var showUpcoming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "HEUTE")
            ForEach(study.todayTasks) { task in
                row(task)
            }
            if study.todayTasks.isEmpty {
                Text("Nichts offen. Was steht heute an?")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                TextField("Neue Aufgabe", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { add() }
                Picker("Wann", selection: $dueTomorrow) {
                    Text("Heute").tag(false)
                    Text("Morgen").tag(true)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                Button("Hinzufügen", systemImage: "plus.circle.fill") { add() }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if !study.upcomingTasks.isEmpty {
                DisclosureGroup("Später (\(study.upcomingTasks.count))", isExpanded: $showUpcoming) {
                    ForEach(study.upcomingTasks) { task in
                        row(task)
                    }
                }
                .font(.subheadline)
            }
        }
        .studyTile()
    }

    private func add() {
        study.addTask(title: draft, dueDay: StudyDay.string(offset: dueTomorrow ? 1 : 0))
        draft = ""
        dueTomorrow = false
    }

    private func row(_ task: StudyTask) -> some View {
        HStack(spacing: 10) {
            Button {
                study.setCompleted(!task.isCompleted, task: task)
            } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(task.isCompleted ? Esro.indigo : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.isCompleted ? "Wieder öffnen" : "Erledigt")
            .sensoryFeedback(.success, trigger: task.isCompleted)

            Text(task.title)
                .strikethrough(task.isCompleted)
                .foregroundStyle(task.isCompleted ? .secondary : .primary)
                .lineLimit(2)
            Spacer(minLength: 4)
            if let due = task.dueDay, due != StudyDay.string(from: Date()) {
                Text(Self.label(for: due))
                    .font(.caption)
                    .foregroundStyle(due < StudyDay.string(from: Date()) ? Color.red : Color.secondary)
            }
            Button {
                study.delete(task)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Aufgabe löschen")
        }
    }

    /// "2027-01-15" → "15.01."
    private static func label(for day: String) -> String {
        let parts = day.split(separator: "-")
        return parts.count == 3 ? "\(parts[2]).\(parts[1])." : day
    }
}

// MARK: - Stapel

/// Karten eines Stapels ansehen, hinzufügen, ändern, löschen.
struct DeckDetailSheet: View {
    let model: LibraryModel
    let deck: Deck

    @State private var editing: CardEditRequest?
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    private var study: StudyModel { model.study }

    var body: some View {
        NavigationStack {
            Group {
                let cards = study.cards(in: deck.id)
                if cards.isEmpty {
                    ContentUnavailableView {
                        Label("Noch keine Karten", systemImage: "rectangle.on.rectangle")
                    } description: {
                        Text("Schreibe, zeichne oder füge ein Bild ein.")
                    } actions: {
                        Button("Erste Karte anlegen") { editing = CardEditRequest(card: nil) }
                            .buttonStyle(.borderedProminent)
                            .tint(Esro.indigo)
                    }
                } else {
                    List(cards) { card in
                        Button {
                            editing = CardEditRequest(card: card)
                        } label: {
                            HStack(spacing: 12) {
                                CardFaceView(text: card.frontText, imageID: card.frontImageID, compact: true)
                                Spacer(minLength: 8)
                                Text(card.dueAt, format: .relative(presentation: .named))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("Löschen", systemImage: "trash", role: .destructive) {
                                study.delete(card)
                            }
                        }
                    }
                }
            }
            .navigationTitle(deck.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fertig") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Stapel löschen", systemImage: "trash") { confirmDelete = true }
                    Button("Neue Karte", systemImage: "plus") { editing = CardEditRequest(card: nil) }
                }
            }
            .sheet(item: $editing) { request in
                CardEditorSheet(model: model, deckID: deck.id, card: request.card)
            }
            .alert("Stapel und alle Karten löschen?", isPresented: $confirmDelete) {
                Button("Löschen", role: .destructive) {
                    study.delete(deck)
                    dismiss()
                }
                Button("Abbrechen", role: .cancel) {}
            }
        }
    }
}

struct CardEditRequest: Identifiable {
    let id = UUID()
    let card: Card?
}

// MARK: - Lernen

struct ReviewRequest: Identifiable {
    let id = UUID()
    let cards: [Card]
}

/// Eine Lernsitzung: Karte antippen dreht sie um, dann bewerten.
/// „Nochmal“ hängt die Karte hinten an, bis sie sitzt.
struct ReviewSessionView: View {
    let model: LibraryModel

    @State private var queue: [Card]
    @State private var isFlipped = false
    @State private var reviewed = 0
    private let total: Int
    @Environment(\.dismiss) private var dismiss

    init(model: LibraryModel, cards: [Card]) {
        self.model = model
        total = cards.count
        _queue = State(initialValue: cards)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                if let card = queue.first {
                    ProgressView(value: Double(min(reviewed, total)), total: Double(max(1, total)))
                        .tint(Esro.indigo)
                    cardStack(card)
                    controls(card)
                } else {
                    finished
                }
            }
            .padding(20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(queue.isEmpty ? "" : "Noch \(queue.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Beenden") { dismiss() }
                }
            }
        }
    }

    /// Die aktuelle Karte; dahinter schimmert der Rest des Stapels durch.
    private func cardStack(_ card: Card) -> some View {
        ZStack {
            if queue.count > 2 { backCard(depth: 2) }
            if queue.count > 1 { backCard(depth: 1) }
            FlipCardView(card: card, isFlipped: isFlipped)
                .id(card.id)
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.96).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)))
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) { isFlipped.toggle() }
                }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: isFlipped)
    }

    private func backCard(depth: Int) -> some View {
        RoundedRectangle(cornerRadius: 28, style: .continuous)
            .fill(Color(uiColor: .secondarySystemGroupedBackground))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 4)
            .padding(.horizontal, CGFloat(depth) * 12)
            .offset(y: CGFloat(depth) * 10)
    }

    @ViewBuilder
    private func controls(_ card: Card) -> some View {
        if isFlipped {
            HStack(spacing: 10) {
                ratingButton(card, .again, title: "Nochmal", color: .red)
                ratingButton(card, .hard, title: "Schwer", color: Esro.visor)
                ratingButton(card, .good, title: "Gut", color: Esro.indigo)
                ratingButton(card, .easy, title: "Einfach", color: .green)
            }
        } else {
            Text("Tippe auf die Karte, um sie umzudrehen")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(height: 52)
        }
    }

    private var finished: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 64))
                .foregroundStyle(Esro.indigo)
                .symbolEffect(.bounce, value: queue.isEmpty)
            Text("Geschafft").font(.largeTitle.weight(.bold))
            Text(reviewed == 1 ? "1 Karte gelernt" : "\(reviewed) Karten gelernt")
                .foregroundStyle(.secondary)
            Button("Fertig") { dismiss() }
                .buttonStyle(.borderedProminent)
                .tint(Esro.indigo)
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sensoryFeedback(.success, trigger: queue.isEmpty)
    }

    private func ratingButton(_ card: Card, _ rating: CardScheduler.Rating, title: String, color: Color) -> some View {
        Button {
            rate(card, rating)
        } label: {
            VStack(spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(CardScheduler.label(for: rating, card: card)).font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .tint(color)
    }

    private func rate(_ card: Card, _ rating: CardScheduler.Rating) {
        let next = model.study.review(card, rating: rating)
        isFlipped = false // die nächste Karte zeigt wieder ihre Vorderseite
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            queue.removeFirst()
            if rating == .again { queue.append(next) }
        }
        if rating != .again { reviewed += 1 }
    }
}

// MARK: - Lasso → Karte

struct CardCapture: Identifiable {
    let id = UUID()
    let front: Data
    var back: Data?
}

/// Lernkarte aus dem, was mit dem Lasso eingekreist wurde.
struct LassoCardSheet: View {
    let model: LibraryModel
    let capture: CardCapture
    /// Rückseite ebenfalls einkreisen: Fenster zu, Vorderseite merken.
    let onCircleBack: (Data) -> Void

    @State private var deckID: UUID?
    @State private var newDeckName = ""
    @State private var backText = ""
    @State private var isSaving = false
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    private var study: StudyModel { model.study }
    private static let newDeckTag = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    private var canSave: Bool {
        guard deckID != nil else { return false }
        return deckID != Self.newDeckTag || !newDeckName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Vorderseite") {
                    capturedImage(capture.front)
                }
                Section("Rückseite") {
                    if let back = capture.back {
                        capturedImage(back)
                    } else {
                        Button("Im Notizbuch einkreisen", systemImage: "lasso") {
                            onCircleBack(capture.front)
                            dismiss()
                        }
                    }
                    TextField("Antwort als Text", text: $backText, axis: .vertical)
                }
                Section("Stapel") {
                    Picker("Stapel", selection: $deckID) {
                        Text("Wählen").tag(UUID?.none)
                        ForEach(study.decks) { Text($0.name).tag(UUID?.some($0.id)) }
                        Text("Neuer Stapel").tag(UUID?.some(Self.newDeckTag))
                    }
                    if deckID == Self.newDeckTag {
                        TextField("Name des Stapels", text: $newDeckName)
                    }
                }
                if failed {
                    Text("Die Karte konnte nicht gespeichert werden.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Neue Lernkarte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        Task { await save() }
                    }
                    .disabled(!canSave || isSaving)
                }
            }
            .onAppear {
                if deckID == nil { deckID = study.decks.last?.id }
            }
        }
    }

    @ViewBuilder
    private func capturedImage(_ data: Data) -> some View {
        if let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 180)
                .frame(maxWidth: .infinity)
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        guard let frontID = await model.addImage(capture.front) else {
            failed = true
            return
        }
        var backID: UUID?
        if let back = capture.back {
            guard let id = await model.addImage(back) else {
                failed = true
                return
            }
            backID = id
        }
        var target = deckID
        if target == Self.newDeckTag { target = study.createDeck(name: newDeckName).id }
        guard let target else { return }
        study.createCard(deckID: target, frontText: "", backText: backText, frontImageID: frontID, backImageID: backID)
        dismiss()
    }
}
