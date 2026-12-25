import InkCore
import SwiftUI
import UIKit
import UserNotifications

/// Führt die laufende Mission: überlebt Neustarts, merkt, wenn man die App verlässt,
/// und schreibt die geschaffte Mission gut.
@MainActor
@Observable
final class MissionControl {
    static let shared = MissionControl()

    private static let missionKey = "esro.mission"
    private static let creditedKey = "esro.mission.credited"
    private static let nudgeID = "esro.mission.nudge"
    private static let lockedEndID = "esro.mission.lockedEnd"
    /// Sekunden, die der Countdown vor dem Abheben braucht.
    private static let countdown: TimeInterval = 4.5

    private(set) var mission: FocusMission?

    @ObservationIgnored private var credited = false
    @ObservationIgnored private var lockedAt: Date?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var lockObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var onComplete: (@MainActor (FocusMission) -> Void)?

    private init() {
        let defaults = UserDefaults.standard
        credited = defaults.bool(forKey: Self.creditedKey)
        if let data = defaults.data(forKey: Self.missionKey),
           var saved = try? JSONDecoder().decode(FocusMission.self, from: data) {
            // Die App wurde beendet, während man weg war.
            saved.comeBack(at: Date())
            mission = saved
        }
        lockObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
            object: nil, queue: .main
        ) { _ in
            let at = Date()
            Task { @MainActor in MissionControl.shared.deviceLocked(at: at) }
        }
    }

    /// Einmal beim Start der Bibliothek: Wohin geschaffte Missionen gemeldet werden.
    func connect(onComplete: @escaping @MainActor (FocusMission) -> Void) {
        self.onComplete = onComplete
        refresh()
    }

    func launch(title: String, minutes: Int) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        mission = FocusMission(
            title: name.isEmpty ? "Fokus" : name,
            duration: TimeInterval(minutes) * 60,
            startedAt: Date().addingTimeInterval(Self.countdown))
        credited = false
        lockedAt = nil
        refresh()
        Task { _ = await Reminders.requestPermission() }
    }

    func rescue() {
        mission?.rescue(at: Date())
        refresh()
    }

    /// Mission beenden oder das Ergebnis schließen.
    func clear() {
        mission = nil
        credited = false
        cancelNotifications()
        refresh()
    }

    func sceneChanged(to phase: ScenePhase) {
        guard mission != nil else { return }
        let now = Date()
        switch phase {
        case .background:
            mission?.leave(at: now)
            persist()
            scheduleNudge()
        case .active:
            mission?.comeBack(at: now, lockedAt: lockedAt)
            lockedAt = nil
            cancelNotifications()
            refresh()
        default:
            break
        }
    }

    private func deviceLocked(at date: Date) {
        guard mission?.awaySince != nil else { return }
        lockedAt = date
        cancelNotifications()
        // Zurückkommen lohnt sich, sobald die Zeit um ist.
        if let mission, mission.status == .flying {
            let left = mission.duration - mission.focused(at: mission.awaySince ?? date)
            notify(id: Self.lockedEndID, after: left, title: "Mission geschafft", body: "Komm zurück, deine Rakete ist gelandet.")
        }
    }

    /// Zustand prüfen, speichern, Uhr und Display darauf einstellen.
    private func refresh() {
        tick()
        persist()
        let flying = mission?.status == .flying
        UIApplication.shared.isIdleTimerDisabled = flying
        if mission != nil, ticker == nil {
            ticker = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    self?.tick()
                }
            }
        } else if mission == nil {
            ticker?.cancel()
            ticker = nil
        }
    }

    private func tick() {
        guard var copy = mission else { return }
        copy.update(at: Date())
        // Nur bei echten Änderungen melden, sonst würden Ansichten jede Sekunde neu aufgebaut.
        if copy != mission {
            mission = copy
            persist()
            UIApplication.shared.isIdleTimerDisabled = copy.status == .flying
        }
        if copy.status == .completed, !credited, let onComplete {
            credited = true
            onComplete(copy)
            persist()
        }
    }

    private func persist() {
        let defaults = UserDefaults.standard
        defaults.set(credited, forKey: Self.creditedKey)
        if let mission, let data = try? JSONEncoder().encode(mission) {
            defaults.set(data, forKey: Self.missionKey)
        } else {
            defaults.removeObject(forKey: Self.missionKey)
        }
    }

    private func scheduleNudge() {
        guard mission?.status == .flying else { return }
        notify(id: Self.nudgeID, after: FocusMission.grace + 5, title: "Deine Rakete verliert Treibstoff", body: "Komm zurück zur Mission, dann fliegt sie weiter.")
    }

    private func notify(id: String, after seconds: TimeInterval, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    private func cancelNotifications() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.nudgeID, Self.lockedEndID])
    }
}

// MARK: - Losfliegen

/// Aufgabe und Zeit wählen.
struct MissionSetupSheet: View {
    let study: StudyModel
    let onLaunch: () -> Void

    @State private var title = ""
    @State private var minutes = 25
    @Environment(\.dismiss) private var dismiss

    private static let durations = [2, 5, 15, 25, 45, 60]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Spacer()
                        if let rocket = SpaceArt.rocket {
                            Image(uiImage: rocket)
                                .resizable()
                                .scaledToFit()
                                .frame(height: 130)
                                .modifier(GentleFloat(seed: 4))
                        }
                        Spacer()
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "WORAN ARBEITEST DU?")
                        TextField("Zum Beispiel: Kapitel 3 lesen", text: $title)
                            .textFieldStyle(.roundedBorder)
                        if !study.todayTasks.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(study.todayTasks.prefix(6)) { task in
                                        Button(task.title) { title = task.title }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "WIE VIELE MINUTEN?")
                        HStack(spacing: 8) {
                            ForEach(Self.durations, id: \.self) { value in
                                Button {
                                    minutes = value
                                } label: {
                                    Text("\(value)")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(
                                            minutes == value ? Esro.indigo : Color.secondary.opacity(0.12),
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .foregroundStyle(minutes == value ? Color.white : Color.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Text(hint)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        MissionControl.shared.launch(title: title, minutes: minutes)
                        onLaunch()
                        dismiss()
                    } label: {
                        Label("Countdown starten", systemImage: "flame.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Esro.indigo)
                    .controlSize(.large)
                }
                .padding(20)
            }
            .navigationTitle("Neue Mission")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
        }
    }

    private var hint: String {
        if minutes < FocusMission.learningDayMinutes {
            return "Nur anfangen: Zwei Minuten schafft jeder. Für einen Lerntag zählen Missionen ab \(FocusMission.learningDayMinutes) Minuten."
        }
        return "Du darfst alles in der App benutzen. Bist du länger als \(Int(FocusMission.grace)) Sekunden weg, verliert die Rakete Treibstoff."
    }
}

// MARK: - Flug

/// Sterne, die an der Rakete vorbeiziehen.
private struct WarpField: View {
    let speed: Double
    let time: TimeInterval

    var body: some View {
        let speed = self.speed, time = self.time
        Canvas { ctx, size in
            let width = Double(size.width), height = Double(size.height)
            var rnd = SeededRandom(seed: 90_017)
            for _ in 0..<110 {
                let depth = rnd.next()
                let x: Double = rnd.next() * width
                let startY: Double = rnd.next() * height
                let rate: Double = 18 + depth * depth * 190
                let y: Double = (startY + time * rate).truncatingRemainder(dividingBy: height + 40) - 20
                let length: Double = max(1, rate * speed * 0.1)
                let alpha: Double = 0.2 + depth * 0.65
                var line = Path()
                line.move(to: CGPoint(x: x, y: y))
                line.addLine(to: CGPoint(x: x, y: y - length))
                ctx.stroke(line, with: .color(.white.opacity(alpha)), style: StrokeStyle(lineWidth: 0.6 + depth, lineCap: .round))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Der Mond, auf den die Rakete zufliegt. Er wächst mit dem Fortschritt.
private struct DestinationMoon: View {
    let progress: Double

    var body: some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [Color(hex: 0xFFF0D2), Color(hex: 0xD7B791), Color(hex: 0x54402F), Color(hex: 0x130E10)],
                    center: UnitPoint(x: 0.32, y: 0.3), startRadius: 1, endRadius: 130))
            .overlay {
                GeometryReader { geo in
                    let w = geo.size.width
                    ForEach(0..<5, id: \.self) { index in
                        let spots: [(CGFloat, CGFloat, CGFloat)] = [(0.3, 0.36, 0.13), (0.56, 0.26, 0.08), (0.47, 0.58, 0.17), (0.22, 0.66, 0.07), (0.7, 0.55, 0.06)]
                        let spot = spots[index]
                        Circle()
                            .fill(Color.black.opacity(0.16))
                            .frame(width: w * spot.2, height: w * spot.2)
                            .position(x: w * spot.0, y: w * spot.1)
                    }
                }
            }
            .shadow(color: Color(hex: 0xFFE5B8).opacity(0.4), radius: 24)
            .scaleEffect(0.22 + 0.78 * progress)
    }
}

/// Flammen aus dem Triebwerk.
private struct RocketFlame: View {
    let time: TimeInterval
    let power: Double

    var body: some View {
        let flicker = 0.82 + 0.18 * sin(time * 31) * sin(time * 17 + 1)
        ZStack(alignment: .top) {
            Ellipse()
                .fill(LinearGradient(
                    colors: [Color(hex: 0xFFD76A), Color(hex: 0xFF7A1F), Color(hex: 0xE3261C).opacity(0)],
                    startPoint: .top, endPoint: .bottom))
                .frame(width: 38, height: 100 * power * flicker)
            Ellipse()
                .fill(LinearGradient(colors: [.white, Color(hex: 0xFFE9A8).opacity(0)], startPoint: .top, endPoint: .bottom))
                .frame(width: 18, height: 58 * power * flicker)
        }
        .blur(radius: 2.5)
        .blendMode(.plusLighter)
    }
}

struct MissionFlightView: View {
    let study: StudyModel

    @State private var confirmAbort = false
    @State private var burst = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var control: MissionControl { MissionControl.shared }

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1.0 / 30.0, paused: false)) { timeline in
            GeometryReader { geo in
                ZStack {
                    Color(hex: 0x05040B).ignoresSafeArea()
                    if let nebula = SpaceArt.nebula {
                        Image(uiImage: nebula)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                            .opacity(0.6)
                            .ignoresSafeArea()
                    }
                    if let mission = control.mission {
                        content(mission, now: timeline.date, size: geo.size)
                    }
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .supernova(trigger: burst)
        .sensoryFeedback(.success, trigger: burst)
        .onChange(of: control.mission?.status) { _, status in
            if status == .completed { burst += 1 }
            if status == nil { dismiss() }
        }
        .task {
            if control.mission?.status == .completed { burst += 1 }
        }
        .alert("Mission abbrechen?", isPresented: $confirmAbort) {
            Button("Abbrechen", role: .destructive) { control.clear() }
            Button("Weiterfliegen", role: .cancel) {}
        } message: {
            Text("Die Zeit dieser Mission zählt dann nicht.")
        }
    }

    @ViewBuilder
    private func content(_ mission: FocusMission, now: Date, size: CGSize) -> some View {
        let time = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
        switch mission.status {
        case .flying:
            flying(mission, now: now, time: time, size: size)
        case .lost:
            lost(mission, now: now, time: time, size: size)
        case .completed:
            completed(mission, time: time, size: size)
        }
    }

    private func flying(_ mission: FocusMission, now: Date, time: TimeInterval, size: CGSize) -> some View {
        let waiting = mission.startedAt.timeIntervalSince(now)
        let counting = waiting > 0
        // Abheben: Die Rakete steigt in den ersten Sekunden von unten auf.
        let rise = min(1, max(0, -waiting / 2.5))
        let eased = rise * rise * (3 - 2 * rise)
        let rocketHeight = min(size.height * 0.3, 240)
        let shake = reduceMotion || !counting ? 0 : sin(time * 70) * min(2.5, max(0, 3.5 - waiting))
        let wobble = reduceMotion ? 0 : sin(time * 1.1) * 1.8
        return ZStack {
            WarpField(speed: counting ? 0.05 : 0.05 + 0.95 * eased, time: reduceMotion ? 0 : time * (counting ? 0.05 : 1))
                .ignoresSafeArea()
            VStack(spacing: 0) {
                header(mission.title)
                DestinationMoon(progress: mission.progress(at: now))
                    .frame(width: min(size.height * 0.22, 180), height: min(size.height * 0.22, 180))
                Spacer(minLength: 0)
                rocket(height: rocketHeight, time: time, flame: counting ? max(0, 0.6 - waiting * 0.2) : 0.8 + 0.2 * eased)
                    .offset(x: shake, y: CGFloat(1 - eased) * size.height * 0.07)
                    .rotationEffect(.degrees(wobble))
                Spacer(minLength: 0)
                if counting {
                    Text(waiting > 1.5 ? "\(Int(waiting.rounded(.up)) - 1)" : "Start")
                        .font(.system(size: 64, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(height: 150)
                } else {
                    Text(StudyTimer.format(mission.remaining(at: now)))
                        .font(.system(size: 60, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    fuelGauge(mission.fuel)
                        .padding(.top, 10)
                    Button {
                        dismiss()
                    } label: {
                        Text("In der App weiterarbeiten").frame(minWidth: 220)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Esro.indigo)
                    .controlSize(.large)
                    .padding(.top, 16)
                }
            }
            .padding(.bottom, 24)
        }
    }

    private func lost(_ mission: FocusMission, now: Date, time: TimeInterval, size: CGSize) -> some View {
        ZStack {
            WarpField(speed: 0.02, time: reduceMotion ? 0 : time * 0.03).ignoresSafeArea()
            VStack(spacing: 14) {
                header(mission.title)
                Spacer(minLength: 0)
                rocket(height: min(size.height * 0.26, 210), time: time, flame: 0)
                    .rotationEffect(.degrees(reduceMotion ? 68 : 68 + sin(time * 0.5) * 5))
                    .saturation(0.6)
                Spacer(minLength: 0)
                Text("Der Tank ist leer")
                    .font(.system(.title, design: .serif, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Noch \(StudyTimer.format(mission.remaining(at: now))). Mit einer Rettungsmission geht es genau hier weiter.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
                Button {
                    control.rescue()
                } label: {
                    Label("Rettungsmission", systemImage: "fuelpump.fill").frame(minWidth: 220)
                }
                .buttonStyle(.borderedProminent)
                .tint(Esro.visor)
                .controlSize(.large)
            }
            .padding(.bottom, 24)
        }
    }

    private func completed(_ mission: FocusMission, time: TimeInterval, size: CGSize) -> some View {
        let week = StudyWeeks.daysThisWeek(days: study.learningDays)
        let pulse = reduceMotion ? 1 : 1 + 0.04 * sin(time * 1.4)
        return ZStack {
            LivingStars(count: 120, seed: 21).ignoresSafeArea()
            VStack(spacing: 14) {
                Spacer(minLength: 0)
                ZStack {
                    if let nova = SpaceArt.supernova {
                        Image(uiImage: nova)
                            .resizable()
                            .frame(width: min(size.width, size.height) * 0.75, height: min(size.width, size.height) * 0.75)
                            .blendMode(.screen)
                            .scaleEffect(pulse)
                    }
                    rocket(height: min(size.height * 0.22, 180), time: time, flame: 0)
                }
                Spacer(minLength: 0)
                Text("Mission geschafft")
                    .font(.system(size: 36, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                Text(summary(mission, week: week))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
                Button {
                    control.clear()
                    dismiss()
                } label: {
                    Text("Fertig").frame(minWidth: 180)
                }
                .buttonStyle(.borderedProminent)
                .tint(Esro.indigo)
                .controlSize(.large)
                .padding(.top, 6)
            }
            .padding(.bottom, 24)
        }
    }

    private func summary(_ mission: FocusMission, week: Int) -> String {
        let focus = "„\(mission.title)“: \(mission.minutes) Minuten Fokus."
        guard mission.countsAsLearningDay else {
            return focus + " Der Anfang ist gemacht. Ab \(FocusMission.learningDayMinutes) Minuten zählt es als Lerntag."
        }
        if week >= StudyWeeks.goal { return focus + " Deine Lernwoche ist geschafft, das gibt ein Kartenpäckchen." }
        return focus + " Diese Woche \(week) von \(StudyWeeks.goal) Lerntagen."
    }

    private func header(_ title: String) -> some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Verkleinern")
            Spacer()
            Text(title)
                .font(.headline)
                .lineLimit(1)
            Spacer()
            Button {
                confirmAbort = true
            } label: {
                Image(systemName: "xmark")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Mission abbrechen")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }

    private func rocket(height: CGFloat, time: TimeInterval, flame: Double) -> some View {
        ZStack {
            if flame > 0 {
                RocketFlame(time: reduceMotion ? 0 : time, power: flame)
                    .offset(y: height * 0.44)
                    .frame(height: 0, alignment: .top)
            }
            if let image = SpaceArt.rocket {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(height: height)
            }
        }
    }

    private func fuelGauge(_ fuel: Double) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "fuelpump.fill")
                .font(.caption)
                .foregroundStyle(fuel < 0.3 ? Color.red : Esro.visor)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.15))
                    Capsule()
                        .fill(fuel < 0.3 ? Color.red : Esro.visor)
                        .frame(width: geo.size.width * CGFloat(fuel))
                }
            }
            .frame(width: 170, height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Treibstoff \(Int(fuel * 100)) Prozent")
    }
}

// MARK: - Während der Arbeit

/// Kleine Anzeige, solange man in der App weiterarbeitet. Bewegt sich nicht,
/// nur die Zeit zählt: Beim Schreiben soll nichts ablenken.
struct MissionOverlay: ViewModifier {
    let study: StudyModel

    @State private var showFlight = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if let mission = MissionControl.shared.mission {
                    Button {
                        showFlight = true
                    } label: {
                        pill(mission)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 62)
                    .padding(.trailing, 14)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .fullScreenCover(isPresented: $showFlight) {
                MissionFlightView(study: study)
            }
    }

    private func pill(_ mission: FocusMission) -> some View {
        HStack(spacing: 7) {
            if let rocket = SpaceArt.rocket {
                Image(uiImage: rocket)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 24)
                    .rotationEffect(.degrees(mission.status == .lost ? 68 : 0))
            }
            switch mission.status {
            case .flying:
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    Text(StudyTimer.format(mission.remaining(at: timeline.date)))
                        .monospacedDigit()
                }
            case .lost:
                Text("Tank leer")
            case .completed:
                Text("Geschafft")
            }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(mission.status == .lost ? Color.red : mission.status == .completed ? Esro.visor : Color.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .esroGlass(in: Capsule())
        .accessibilityLabel("Mission \(mission.title) anzeigen")
    }
}
