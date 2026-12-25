import InkCore
import SwiftUI
import UIKit

/// Lernen: heute zu tun, Gewohnheiten und Kartenstapel auf einen Blick.
struct StudyHomeView: View {
    let model: LibraryModel

    @State private var session: ReviewRequest?
    @State private var openDeck: Deck?
    @State private var newDeckName = ""
    @State private var showNewDeck = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var study: StudyModel { model.study }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if sizeClass == .compact {
                    TodayTasksCard(study: study)
                    HabitsCard(study: study)
                } else {
                    HStack(alignment: .top, spacing: 20) {
                        TodayTasksCard(study: study)
                        HabitsCard(study: study)
                    }
                }
                decksSection
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .background(LibraryBackground())
        .navigationTitle("Lernen")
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

    private var decksSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(text: "LERNKARTEN")
                Spacer()
                Button("Neuer Stapel", systemImage: "plus") { showNewDeck = true }
                    .font(.subheadline)
            }
            if study.decks.isEmpty {
                Text("Lege einen Stapel an, oder kreise in einem Notizbuch etwas mit dem Lasso ein und wähle „Lernkarte“.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                if study.dueCount > 0 {
                    Button {
                        session = ReviewRequest(cards: study.dueCards(in: nil))
                    } label: {
                        Label("Alle fälligen lernen (\(study.dueCount))", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Esro.indigo)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                    ForEach(study.decks) { deck in
                        deckTile(deck)
                    }
                }
            }
        }
    }

    private func deckTile(_ deck: Deck) -> some View {
        let due = study.dueCards(in: deck.id)
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                openDeck = deck
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(deck.name).font(.headline).lineLimit(1)
                    Text("\(study.cards(in: deck.id).count) Karten · \(due.count) fällig")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
        .padding(16)
        .studyCard()
    }
}

extension View {
    /// Runde Karte wie im restlichen Lernbereich.
    func studyCard() -> some View {
        background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.05), radius: 10, y: 4)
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .studyCard()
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

// MARK: - Gewohnheiten

struct HabitsCard: View {
    let study: StudyModel

    @State private var draft = ""

    /// Die letzten sieben Tage, heute ganz rechts.
    private var days: [String] {
        (-6...0).map { StudyDay.string(offset: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "GEWOHNHEITEN")
            ForEach(study.habits) { habit in
                row(habit)
            }
            if study.habits.isEmpty {
                Text("Was willst du regelmäßig tun? Zum Beispiel: 30 Minuten lernen.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                TextField("Neue Gewohnheit", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { add() }
                Button("Hinzufügen", systemImage: "plus.circle.fill") { add() }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .studyCard()
    }

    private func add() {
        study.addHabit(name: draft)
        draft = ""
    }

    private func row(_ habit: Habit) -> some View {
        let streak = study.streak(of: habit)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(habit.name).font(.subheadline.weight(.medium)).lineLimit(1)
                Spacer()
                if streak > 0 {
                    Label("\(streak)", systemImage: "flame.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Esro.visor)
                }
            }
            HStack(spacing: 6) {
                ForEach(days, id: \.self) { day in
                    dayButton(habit, day: day)
                }
            }
        }
        .contextMenu {
            Button("Gewohnheit löschen", systemImage: "trash", role: .destructive) {
                study.delete(habit)
            }
        }
    }

    private func dayButton(_ habit: Habit, day: String) -> some View {
        let checked = study.isChecked(habit, day: day)
        return Button {
            study.toggle(habit, day: day)
        } label: {
            Text(String(day.suffix(2)))
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(checked ? Esro.indigo : Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .foregroundStyle(checked ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: checked)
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
                    ContentUnavailableView(
                        "Noch keine Karten",
                        systemImage: "rectangle.on.rectangle",
                        description: Text("Füge eine Karte hinzu oder erstelle sie im Notizbuch mit dem Lasso."))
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
                CardEditorSheet(study: study, deckID: deck.id, card: request.card)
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

struct CardEditorSheet: View {
    let study: StudyModel
    let deckID: UUID
    let card: Card?

    @State private var front: String
    @State private var back: String
    @Environment(\.dismiss) private var dismiss

    init(study: StudyModel, deckID: UUID, card: Card?) {
        self.study = study
        self.deckID = deckID
        self.card = card
        _front = State(initialValue: card?.frontText ?? "")
        _back = State(initialValue: card?.backText ?? "")
    }

    private var isEmpty: Bool {
        front.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && back.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && card?.frontImageID == nil
            && card?.backImageID == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Vorderseite") {
                    if let image = card?.frontImageID {
                        CardFaceView(text: "", imageID: image, compact: false)
                    }
                    TextField("Frage", text: $front, axis: .vertical)
                }
                Section("Rückseite") {
                    if let image = card?.backImageID {
                        CardFaceView(text: "", imageID: image, compact: false)
                    }
                    TextField("Antwort", text: $back, axis: .vertical)
                }
            }
            .navigationTitle(card == nil ? "Neue Karte" : "Karte bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        if let card {
                            study.update(card, frontText: front, backText: back)
                        } else {
                            study.createCard(deckID: deckID, frontText: front, backText: back, frontImageID: nil, backImageID: nil)
                        }
                        dismiss()
                    }
                    .disabled(isEmpty)
                }
            }
        }
    }
}

/// Eine Seite einer Karte: Text, Handschrift oder beides.
struct CardFaceView: View {
    let text: String
    let imageID: UUID?
    let compact: Bool

    var body: some View {
        VStack(spacing: compact ? 4 : 14) {
            if let imageID {
                if let image = PageImages.shared.image(imageID) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: compact ? 44 : 320)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    ProgressView()
                }
            }
            if !text.isEmpty {
                Text(text)
                    .font(compact ? .subheadline : .title2)
                    .multilineTextAlignment(compact ? .leading : .center)
                    .lineLimit(compact ? 2 : nil)
            }
        }
    }
}

// MARK: - Lernen

struct ReviewRequest: Identifiable {
    let id = UUID()
    let cards: [Card]
}

/// Eine Lernsitzung: Karte ansehen, umdrehen, bewerten.
/// „Nochmal“ hängt die Karte hinten an, bis sie sitzt.
struct ReviewSessionView: View {
    let model: LibraryModel

    @State private var queue: [Card]
    @State private var showBack = false
    @State private var reviewed = 0
    @Environment(\.dismiss) private var dismiss

    init(model: LibraryModel, cards: [Card]) {
        self.model = model
        _queue = State(initialValue: cards)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let card = queue.first {
                    cardView(card)
                    if showBack {
                        ratingButtons(card)
                    } else {
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showBack = true }
                        } label: {
                            Text("Antwort zeigen").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Esro.indigo)
                        .controlSize(.large)
                    }
                } else {
                    ContentUnavailableView(
                        "Geschafft",
                        systemImage: "checkmark.seal.fill",
                        description: Text(reviewed == 1 ? "1 Karte gelernt." : "\(reviewed) Karten gelernt."))
                    Button("Fertig") { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .tint(Esro.indigo)
                }
            }
            .padding(20)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LibraryBackground())
            .navigationTitle(queue.isEmpty ? "" : "Noch \(queue.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Beenden") { dismiss() }
                }
            }
        }
    }

    private func cardView(_ card: Card) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                CardFaceView(text: card.frontText, imageID: card.frontImageID, compact: false)
                if showBack {
                    Divider()
                    CardFaceView(text: card.backText, imageID: card.backImageID, compact: false)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(24)
        }
        .studyCard()
    }

    private func ratingButtons(_ card: Card) -> some View {
        HStack(spacing: 10) {
            ratingButton(card, .again, title: "Nochmal", color: .red)
            ratingButton(card, .hard, title: "Schwer", color: Esro.visor)
            ratingButton(card, .good, title: "Gut", color: Esro.indigo)
            ratingButton(card, .easy, title: "Einfach", color: .green)
        }
    }

    private func ratingButton(_ card: Card, _ rating: CardScheduler.Rating, title: String, color: Color) -> some View {
        Button {
            rate(card, rating)
        } label: {
            VStack(spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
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
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            queue.removeFirst()
            if rating == .again { queue.append(next) }
            showBack = false
        }
        reviewed += 1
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
