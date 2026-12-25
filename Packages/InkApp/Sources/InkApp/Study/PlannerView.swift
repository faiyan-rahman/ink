import InkCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications

/// Einstellungen für Erinnerungen. Gelten pro Gerät: Das iPhone darf erinnern,
/// ohne dass auch das iPad klingelt.
struct ReminderSettings: Codable, Equatable {
    var eventsEnabled = false
    var eventLeadMinutes = 15
    var cardsEnabled = false
    var cardsMinuteOfDay = 18 * 60
    var habitsEnabled = false
    var habitsMinuteOfDay = 20 * 60

    private static let key = "esro.reminders"

    static func load() -> ReminderSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let stored = try? JSONDecoder().decode(ReminderSettings.self, from: data)
        else { return ReminderSettings() }
        return stored
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    var anyEnabled: Bool { eventsEnabled || cardsEnabled || habitsEnabled }
}

/// Plant die Mitteilungen auf diesem Gerät neu. Läuft ohne Server und ohne
/// bezahltes Apple-Konto.
@MainActor
enum Reminders {
    /// Ergebnis: `false`, wenn Mitteilungen nicht erlaubt sind.
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func reschedule(events: [CalendarEvent]) {
        let settings = ReminderSettings.load()
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard settings.anyEnabled else { return }

        if settings.cardsEnabled {
            addDaily(id: "esro.cards", title: "Zeit zum Lernen", body: "Deine Lernkarten warten.", minuteOfDay: settings.cardsMinuteOfDay, center: center)
        }
        if settings.habitsEnabled {
            addDaily(id: "esro.habits", title: "Deine Gewohnheiten", body: "Hast du heute schon alles abgehakt?", minuteOfDay: settings.habitsMinuteOfDay, center: center)
        }
        guard settings.eventsEnabled else { return }
        for trigger in ReminderPlan.triggers(events: events, leadMinutes: settings.eventLeadMinutes) {
            let content = UNMutableNotificationContent()
            content.title = trigger.title
            content.body = settings.eventLeadMinutes == 0 ? "Jetzt" : "In \(settings.eventLeadMinutes) Minuten"
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: trigger.fireDate)
            center.add(UNNotificationRequest(
                identifier: "esro.event." + trigger.eventID.uuidString,
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }

    private static func addDaily(id: String, title: String, body: String, minuteOfDay: Int, center: UNUserNotificationCenter) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        var parts = DateComponents()
        parts.hour = minuteOfDay / 60
        parts.minute = minuteOfDay % 60
        center.add(UNNotificationRequest(
            identifier: id,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: true)))
    }
}

/// Lernplan: Die Woche mit Lernzeiten, Prüfungen und Aufgaben.
struct PlannerView: View {
    let study: StudyModel

    @State private var weekOffset = 0
    @State private var editing: EventEditRequest?
    @State private var showReminders = false
    @State private var showImport = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var weekDays: [Date] {
        let calendar = Calendar.current
        let base = calendar.date(byAdding: .weekOfYear, value: weekOffset, to: Date()) ?? Date()
        let start = calendar.dateInterval(of: .weekOfYear, for: base)?.start ?? base
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let exam = study.nextExam {
                    examBanner(exam)
                }
                weekHeader
                if sizeClass == .compact {
                    ForEach(weekDays, id: \.self) { dayColumn($0) }
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 4), spacing: 10) {
                        ForEach(weekDays, id: \.self) { dayColumn($0) }
                    }
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Lernplan")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Plan importieren", systemImage: "square.and.arrow.down") { showImport = true }
                Button("Erinnerungen", systemImage: "bell") { showReminders = true }
                Button("Neu", systemImage: "plus") {
                    editing = EventEditRequest(event: nil, day: Date())
                }
            }
        }
        .sheet(item: $editing) { request in
            EventEditorSheet(study: study, event: request.event, day: request.day)
        }
        .sheet(isPresented: $showReminders) {
            ReminderSettingsSheet(study: study)
        }
        .sheet(isPresented: $showImport) {
            PlanImportSheet(study: study)
        }
    }

    private func examBanner(_ exam: CalendarEvent) -> some View {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: exam.startsAt)).day ?? 0
        return HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text("\(days)").font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                Text(days == 1 ? "Tag" : "Tage").font(.caption2)
            }
            .foregroundStyle(Esro.visor)
            VStack(alignment: .leading, spacing: 2) {
                Text("NÄCHSTE PRÜFUNG").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text(exam.title).font(.headline)
                Text(exam.startsAt, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .studyTile()
    }

    private var weekHeader: some View {
        HStack {
            Button("Vorige Woche", systemImage: "chevron.left") { weekOffset -= 1 }
                .labelStyle(.iconOnly)
            Button(weekOffset == 0 ? "Diese Woche" : "Zu heute") { weekOffset = 0 }
                .font(.headline)
            Button("Nächste Woche", systemImage: "chevron.right") { weekOffset += 1 }
                .labelStyle(.iconOnly)
            Spacer()
        }
    }

    private func dayColumn(_ day: Date) -> some View {
        let calendar = Calendar.current
        let isToday = calendar.isDateInToday(day)
        let events = study.events(on: day)
        let tasks = study.tasks.filter { !$0.isCompleted && $0.dueDay == StudyDay.string(from: day) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(day, format: .dateTime.weekday(.abbreviated).day())
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isToday ? Esro.indigo : Color.primary)
                Spacer()
                Button("Eintragen", systemImage: "plus") {
                    editing = EventEditRequest(event: nil, day: day)
                }
                .labelStyle(.iconOnly)
                .font(.caption)
            }
            ForEach(events) { event in
                Button {
                    editing = EventEditRequest(event: event, day: day)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.startsAt, format: .dateTime.hour().minute())
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(event.title).font(.caption.weight(.medium)).lineLimit(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(
                        (event.isExam ? Esro.visor : Esro.indigo).opacity(0.15),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            ForEach(tasks) { task in
                Label(task.title, systemImage: "circle")
                    .font(.caption)
                    .lineLimit(2)
                    .foregroundStyle(.secondary)
            }
            if events.isEmpty, tasks.isEmpty {
                Text("frei").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .studyTile()
    }
}

struct EventEditRequest: Identifiable {
    let id = UUID()
    let event: CalendarEvent?
    let day: Date
}

struct EventEditorSheet: View {
    let study: StudyModel
    let event: CalendarEvent?

    @State private var title: String
    @State private var start: Date
    @State private var minutes: Int
    @State private var isExam: Bool
    @Environment(\.dismiss) private var dismiss

    init(study: StudyModel, event: CalendarEvent?, day: Date) {
        self.study = study
        self.event = event
        _title = State(initialValue: event?.title ?? "")
        let calendar = Calendar.current
        let defaultStart = calendar.date(bySettingHour: 16, minute: 0, second: 0, of: day) ?? day
        _start = State(initialValue: event?.startsAt ?? defaultStart)
        let length = event.map { Int($0.endsAt.timeIntervalSince($0.startsAt) / 60) } ?? 60
        _minutes = State(initialValue: length)
        _isExam = State(initialValue: event?.isExam ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Was steht an?", text: $title)
                DatePicker("Beginn", selection: $start)
                Stepper("Dauer: \(minutes) Minuten", value: $minutes, in: 15...480, step: 15)
                Toggle("Das ist eine Prüfung", isOn: $isExam).tint(Esro.indigo)
                if let event {
                    Button("Löschen", role: .destructive) {
                        study.delete(event)
                        dismiss()
                    }
                }
            }
            .navigationTitle(event == nil ? "Neuer Eintrag" : "Eintrag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        study.saveEvent(existing: event, title: title, start: start, minutes: minutes, isExam: isExam)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct ReminderSettingsSheet: View {
    let study: StudyModel

    @State private var settings = ReminderSettings.load()
    @State private var denied = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("An Termine erinnern", isOn: $settings.eventsEnabled).tint(Esro.indigo)
                    if settings.eventsEnabled {
                        Picker("Vorher", selection: $settings.eventLeadMinutes) {
                            Text("Zur Startzeit").tag(0)
                            Text("5 Minuten").tag(5)
                            Text("15 Minuten").tag(15)
                            Text("1 Stunde").tag(60)
                            Text("1 Tag").tag(1440)
                        }
                    }
                }
                Section {
                    Toggle("Täglich ans Lernen erinnern", isOn: $settings.cardsEnabled).tint(Esro.indigo)
                    if settings.cardsEnabled {
                        DatePicker("Uhrzeit", selection: timeBinding(\.cardsMinuteOfDay), displayedComponents: .hourAndMinute)
                    }
                }
                Section {
                    Toggle("Täglich an Gewohnheiten erinnern", isOn: $settings.habitsEnabled).tint(Esro.indigo)
                    if settings.habitsEnabled {
                        DatePicker("Uhrzeit", selection: timeBinding(\.habitsMinuteOfDay), displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text("Gilt nur für dieses Gerät.")
                }
                if denied {
                    Text("Mitteilungen sind nicht erlaubt. Du kannst sie in den iOS-Einstellungen unter EsroNote einschalten.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Erinnerungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        Task { await finish() }
                    }
                }
            }
        }
    }

    private func timeBinding(_ keyPath: WritableKeyPath<ReminderSettings, Int>) -> Binding<Date> {
        Binding(
            get: {
                let minutes = settings[keyPath: keyPath]
                return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                settings[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            })
    }

    private func finish() async {
        settings.save()
        if settings.anyEnabled, await !Reminders.requestPermission() {
            denied = true
            return
        }
        Reminders.reschedule(events: study.events)
        dismiss()
    }
}

/// Lernplan aus Text oder Datei übernehmen. Nichts wird gespeichert, bevor man die
/// erkannten Einträge gesehen hat.
struct PlanImportSheet: View {
    let study: StudyModel

    @State private var text = ""
    @State private var result: PlanImporter.Result?
    @State private var selected: Set<UUID> = []
    @State private var showFiles = false
    @State private var copied = false
    @State private var fileFailed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let result {
                    preview(result)
                } else {
                    input
                }
            }
            .navigationTitle("Plan importieren")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let result {
                        Button("\(selected.count) übernehmen") {
                            study.importPlan(result.items.filter { selected.contains($0.id) })
                            dismiss()
                        }
                        .disabled(selected.isEmpty)
                    } else {
                        Button("Auswerten") { evaluate() }
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: Self.fileTypes) { outcome in
                if case .success(let url) = outcome { load(url) }
            }
        }
    }

    private static var fileTypes: [UTType] {
        var types: [UTType] = [.plainText, .text]
        if let markdown = UTType("net.daringfireball.markdown") { types.append(markdown) }
        return types
    }

    private var input: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Füge deinen Plan ein oder wähle eine Datei, zum Beispiel lernplan.md. Du siehst danach, was erkannt wurde.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.system(.callout, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            HStack {
                Button("Datei wählen", systemImage: "doc") { showFiles = true }
                Button("Einfügen", systemImage: "doc.on.clipboard") {
                    if let pasted = UIPasteboard.general.string { text = pasted }
                }
                Spacer()
                Button(copied ? "Kopiert" : "Anleitung für Claude kopieren", systemImage: copied ? "checkmark" : "sparkles") {
                    UIPasteboard.general.string = PlanImporter.template
                    copied = true
                }
            }
            .font(.subheadline)
            .buttonStyle(.bordered)
            if fileFailed {
                Text("Die Datei konnte nicht gelesen werden.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
    }

    private func preview(_ result: PlanImporter.Result) -> some View {
        List {
            if result.items.isEmpty {
                Text("Hier wurde nichts erkannt. Kopiere die Anleitung für Claude und lass den Plan in diesem Format schreiben.")
                    .foregroundStyle(.secondary)
            }
            Section("Erkannt") {
                ForEach(result.items) { item in
                    Toggle(isOn: binding(item.id)) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                if item.isExam {
                                    Image(systemName: "flag.fill").foregroundStyle(Esro.visor)
                                }
                                Text(item.title)
                            }
                            Text(describe(item)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .tint(Esro.indigo)
                }
            }
            if !result.ignored.isEmpty {
                Section("Nicht erkannt") {
                    ForEach(result.ignored, id: \.self) { line in
                        Text(line).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Button("Zurück zum Text") { self.result = nil }
        }
    }

    private func binding(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { selected.contains(id) },
            set: { isOn in
                if isOn {
                    selected.insert(id)
                } else {
                    selected.remove(id)
                }
            })
    }

    private func describe(_ item: PlanImporter.Item) -> String {
        if let start = item.start {
            let time = start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
            return "Termin · \(time) · \(item.minutes) Min."
        }
        guard let day = item.day else { return "Aufgabe ohne Datum" }
        let parts = day.split(separator: "-")
        return parts.count == 3 ? "Aufgabe · \(parts[2]).\(parts[1])." : "Aufgabe"
    }

    private func evaluate() {
        let parsed = PlanImporter.parse(text)
        selected = Set(parsed.items.map(\.id))
        result = parsed
    }

    private func load(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if let content = try? String(contentsOf: url, encoding: .utf8) {
            text = content
            fileFailed = false
        } else {
            fileFailed = true
        }
    }
}
