import InkCore
import SwiftUI

/// Farben der Tage: von „nichts“ über Blau und Violett bis Gold für „alles geschafft“.
enum HabitColors {
    static func color(level: Int) -> Color {
        switch level {
        case 1: Color(hex: 0x4F7BE0)
        case 2: Color(hex: 0x6C5CE7)
        case 3: Color(hex: 0xB05CE0)
        case 4: Color(hex: 0xF6B93B)
        default: Color.secondary.opacity(0.18)
        }
    }
}

/// Gewohnheiten: ein Punkt für jeden Tag des Jahres. Die Farbe zeigt, wie viel
/// an diesem Tag geschafft wurde. Antippen öffnet den Tag zum Abhaken.
struct HabitsView: View {
    let study: StudyModel

    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var selectedDay = StudyDay.string(from: Date())
    @State private var draft = ""
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var today: String { StudyDay.string(from: Date()) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                CosmicHeader(title: "Gewohnheiten", subtitle: "Jeder Tag wird ein Stern in deinem Jahr", height: 150)
                statsRow
                yearTile
                if sizeClass == .compact {
                    dayTile
                    manageTile
                } else {
                    Grid(horizontalSpacing: 16, verticalSpacing: 16) {
                        GridRow {
                            dayTile
                            manageTile
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .supernova(trigger: study.perfectDayTick)
    }

    // MARK: Zahlen

    private var statsRow: some View {
        let tracked = study.trackedHabits
        let perfect = HabitYear.perfectDays(year: year, habits: tracked, checks: study.checks)
        let best = study.habits.map { study.streak(of: $0) }.max() ?? 0
        let done = study.habits.filter { study.isChecked($0, day: today) }.count
        return HStack(spacing: 12) {
            stat(title: "HEUTE", value: "\(done)/\(study.habits.count)")
            stat(title: "BESTE SERIE", value: "\(best)")
            stat(title: "PERFEKTE TAGE", value: "\(perfect)")
        }
    }

    private func stat(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: title)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(value).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
        }
        .studyTile()
    }

    // MARK: Das Jahr

    private var yearTile: some View {
        // Einmal berechnen statt für jeden der 365 Punkte neu.
        let tracked = study.trackedHabits
        let today = today
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("Voriges Jahr", systemImage: "chevron.left") { year -= 1 }
                    .labelStyle(.iconOnly)
                Text(String(year)).font(.title3.weight(.bold)).monospacedDigit()
                Button("Nächstes Jahr", systemImage: "chevron.right") { year += 1 }
                    .labelStyle(.iconOnly)
                    .disabled(year >= Calendar.current.component(.year, from: Date()))
                Spacer()
                legend
            }
            VStack(spacing: sizeClass == .compact ? 3 : 5) {
                ForEach(1...12, id: \.self) { month in
                    monthRow(month, tracked: tracked, today: today)
                }
            }
        }
        .studyTile()
    }

    private var legend: some View {
        HStack(spacing: 4) {
            Text("wenig").font(.caption2).foregroundStyle(.secondary)
            ForEach(0...4, id: \.self) { level in
                Circle().fill(HabitColors.color(level: level)).frame(width: 10, height: 10)
            }
            Text("alles").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private static let monthNames = ["Jan", "Feb", "Mär", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez"]

    private func monthRow(_ month: Int, tracked: [HabitYear.Tracked], today: String) -> some View {
        let days = HabitYear.days(year: year, month: month)
        return HStack(spacing: sizeClass == .compact ? 2 : 4) {
            Text(Self.monthNames[month - 1])
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 26, alignment: .leading)
            ForEach(0..<31, id: \.self) { index in
                if index < days.count {
                    dayDot(days[index], tracked: tracked, today: today)
                } else {
                    Color.clear.aspectRatio(1, contentMode: .fit)
                }
            }
        }
    }

    private func dayDot(_ day: String, tracked: [HabitYear.Tracked], today: String) -> some View {
        let isFuture = day > today
        let level = isFuture ? 0 : HabitYear.level(HabitYear.fraction(day: day, habits: tracked, checks: study.checks))
        return Circle()
            .fill(HabitColors.color(level: level))
            .opacity(isFuture ? 0.45 : 1)
            .overlay {
                if day == selectedDay {
                    Circle().strokeBorder(Color.primary, lineWidth: 1.5)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .contentShape(Rectangle())
            .onTapGesture {
                if !isFuture { selectedDay = day }
            }
            .accessibilityLabel(day)
    }

    // MARK: Der gewählte Tag

    private var dayTitle: String {
        if selectedDay == today { return "HEUTE" }
        let parts = selectedDay.split(separator: "-")
        return parts.count == 3 ? "\(parts[2]).\(parts[1]).\(parts[0])" : selectedDay
    }

    private var dayTile: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: dayTitle)
            if study.habits.isEmpty {
                Text("Lege eine Gewohnheit an, dann füllt sich dein Jahr Punkt für Punkt.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(study.habits) { habit in
                let checked = study.isChecked(habit, day: selectedDay)
                Button {
                    study.toggle(habit, day: selectedDay)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(checked ? Esro.indigo : Color.secondary)
                        Text(habit.name).lineLimit(2)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: checked)
            }
        }
        .studyTile()
    }

    // MARK: Gewohnheiten verwalten

    private var manageTile: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "MEINE GEWOHNHEITEN")
            ForEach(study.habits) { habit in
                HStack(spacing: 8) {
                    Text(habit.name).font(.subheadline).lineLimit(1)
                    Spacer()
                    let streak = study.streak(of: habit)
                    if streak > 0 {
                        Label("\(streak)", systemImage: "flame.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Esro.visor)
                    }
                    Button {
                        study.delete(habit)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.tertiary)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Gewohnheit löschen")
                }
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
        .studyTile()
    }

    private func add() {
        study.addHabit(name: draft)
        draft = ""
    }
}

/// Die letzten Wochen als kleine Punkte, für die Lernen-Übersicht.
struct HabitRecentDots: View {
    let study: StudyModel

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 14)

    var body: some View {
        let tracked = study.trackedHabits
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach((-27...0).map { StudyDay.string(offset: $0) }, id: \.self) { day in
                Circle()
                    .fill(HabitColors.color(level: HabitYear.level(
                        HabitYear.fraction(day: day, habits: tracked, checks: study.checks))))
                    .aspectRatio(1, contentMode: .fit)
            }
        }
    }
}
