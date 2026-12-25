import Foundation
import SwiftUI
import UIKit

/// Lern-Timer: Stoppuhr oder Fokus-Countdown (25/45/60 Minuten).
/// Läuft weiter, wenn man das Notizbuch wechselt.
@MainActor
@Observable
final class StudyTimer {
    enum Mode: Equatable {
        case stopwatch
        case countdown(TimeInterval)
    }

    static let shared = StudyTimer()

    private(set) var mode: Mode = .stopwatch
    private(set) var isRunning = false
    private(set) var finished = false
    private var accumulated: TimeInterval = 0
    private var startedAt: Date?

    func elapsed(at now: Date) -> TimeInterval {
        accumulated + (startedAt.map { now.timeIntervalSince($0) } ?? 0)
    }

    func display(at now: Date) -> String {
        switch mode {
        case .stopwatch:
            return Self.format(elapsed(at: now))
        case .countdown(let total):
            return Self.format(max(0, total - elapsed(at: now)))
        }
    }

    func toggle() {
        if isRunning {
            accumulated = elapsed(at: Date())
            startedAt = nil
            isRunning = false
        } else {
            if finished { reset() }
            startedAt = Date()
            isRunning = true
        }
    }

    func start(_ mode: Mode) {
        self.mode = mode
        reset()
        toggle()
    }

    func reset() {
        accumulated = 0
        startedAt = nil
        isRunning = false
        finished = false
    }

    /// Countdown abgelaufen? Dann anhalten und kurz vibrieren.
    func checkFinished(at now: Date) {
        guard isRunning, case .countdown(let total) = mode, elapsed(at: now) >= total else { return }
        accumulated = total
        startedAt = nil
        isRunning = false
        finished = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func format(_ interval: TimeInterval) -> String {
        let seconds = Int(interval)
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

/// Timer in der oberen Leiste: Antippen startet/pausiert, gedrückt halten
/// öffnet die Auswahl (Stoppuhr, Fokus-Zeiten, zurücksetzen).
struct StudyTimerView: View {
    let timer: StudyTimer

    var body: some View {
        Menu {
            Button("Stoppuhr", systemImage: "stopwatch") { timer.start(.stopwatch) }
            Button("Fokus 25 Minuten", systemImage: "timer") { timer.start(.countdown(25 * 60)) }
            Button("Fokus 45 Minuten", systemImage: "timer") { timer.start(.countdown(45 * 60)) }
            Button("Fokus 60 Minuten", systemImage: "timer") { timer.start(.countdown(60 * 60)) }
            Divider()
            Button("Zurücksetzen", systemImage: "arrow.counterclockwise") { timer.reset() }
        } label: {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HStack(spacing: 6) {
                    Image(systemName: timer.finished ? "checkmark.circle.fill" : (timer.isRunning ? "pause.fill" : "timer"))
                        .font(.footnote.weight(.semibold))
                    Text(timer.display(at: context.date))
                        .monospacedDigit()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(timer.finished ? .green : (timer.isRunning ? Esro.indigo : .primary))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(timer.isRunning ? Esro.indigo.opacity(0.12) : Color.secondary.opacity(0.1), in: Capsule())
                .onChange(of: context.date) { _, date in timer.checkFinished(at: date) }
            }
        } primaryAction: {
            timer.toggle()
        }
        .accessibilityLabel("Lern-Timer")
    }
}
