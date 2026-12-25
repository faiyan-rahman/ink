import InkCore
import SwiftUI
import UIKit

/// Ein Kurzbefehl auf dem iPhone öffnet `esronote://pause`, bevor eine App aufgeht.
@MainActor
@Observable
final class PauseRequest {
    static let shared = PauseRequest()

    static let url = "esronote://pause"
    private static let countKey = "esro.pause.kept"

    var isPending = false
    private(set) var keptFocusCount = UserDefaults.standard.integer(forKey: PauseRequest.countKey)

    nonisolated static func isPauseURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "esronote"
    }

    /// Man hat sich fürs Anfangen entschieden statt fürs Scrollen.
    func countKeptFocus() {
        keptFocusCount += 1
        UserDefaults.standard.set(keptFocusCount, forKey: Self.countKey)
    }
}

/// Einmal durchatmen, dann entscheiden.
struct PauseView: View {
    let study: StudyModel

    /// Ein Atemzug: vier Sekunden ein, vier Sekunden aus.
    private static let breath: TimeInterval = 8

    @State private var start = Date()
    @State private var isFlying = false
    @State private var showChoice = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var nextTask: String? { study.todayTasks.first?.title }

    var body: some View {
        ZStack {
            if isFlying {
                MissionFlightView(study: study)
            } else {
                breathing
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(Self.breath))
            withAnimation(.easeOut(duration: 0.6)) { showChoice = true }
        }
    }

    private var breathing: some View {
        ZStack {
            Color(hex: 0x05040B).ignoresSafeArea()
            if let nebula = SpaceArt.nebula {
                Color.clear
                    .overlay {
                        Image(uiImage: nebula)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .ignoresSafeArea()
                    .opacity(0.55)
            }
            LivingStars(count: 90, seed: 31, comets: false).ignoresSafeArea()
            VStack(spacing: 26) {
                Spacer(minLength: 10)
                circle
                Spacer(minLength: 10)
                if showChoice {
                    choice.transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(24)
        }
        .environment(\.colorScheme, .dark)
    }

    private var circle: some View {
        let start = self.start, still = reduceMotion
        return TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(start)
            let cycle = elapsed.truncatingRemainder(dividingBy: Self.breath) / Self.breath
            let inhaling = cycle < 0.5
            let wave = 0.5 - 0.5 * cos(cycle * 2 * .pi)
            let scale = still ? 0.85 : 0.55 + 0.45 * wave
            ZStack {
                if let nova = SpaceArt.supernova {
                    Image(uiImage: nova)
                        .resizable()
                        .frame(width: 320, height: 320)
                        .blendMode(.screen)
                        .scaleEffect(scale * 1.15)
                        .opacity(0.4 + 0.6 * wave)
                }
                Circle()
                    .strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5)
                    .frame(width: 240, height: 240)
                    .scaleEffect(scale)
                Text(inhaling ? "Einatmen" : "Ausatmen")
                    .font(.system(size: 26, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 8)
            }
        }
        .frame(height: 330)
    }

    private var choice: some View {
        VStack(spacing: 12) {
            Text("Was wolltest du eigentlich tun?")
                .font(.system(.title2, design: .serif, weight: .semibold))
                .foregroundStyle(.white)
            if let nextTask {
                Label(nextTask, systemImage: "checklist")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
            }
            if PauseRequest.shared.keptFocusCount > 0 {
                Text("Schon \(PauseRequest.shared.keptFocusCount)-mal lieber angefangen")
                    .font(.caption)
                    .foregroundStyle(Esro.visor)
            }
            Button {
                PauseRequest.shared.countKeptFocus()
                if MissionControl.shared.mission == nil {
                    MissionControl.shared.launch(title: nextTask ?? "Nur anfangen", minutes: 5)
                }
                isFlying = true
            } label: {
                Label("5 Minuten anfangen", systemImage: "flame.fill")
                    .frame(maxWidth: 320)
            }
            .buttonStyle(.borderedProminent)
            .tint(Esro.indigo)
            .controlSize(.large)
            Button("Trotzdem weiter") { dismiss() }
                .foregroundStyle(.white.opacity(0.65))
                .padding(.top, 2)
        }
    }
}

/// Anleitung für den Kurzbefehl.
struct PauseSetupSheet: View {
    let study: StudyModel

    @State private var showTest = false
    @State private var copied = false
    @Environment(\.dismiss) private var dismiss

    private static let steps: [(String, String)] = [
        ("Kurzbefehle öffnen", "In der App „Kurzbefehle“ unten auf „Automation“ tippen, dann auf das Plus."),
        ("App wählen", "„App“ wählen, dann Instagram, TikTok oder was dich sonst einfängt. „Wird geöffnet“ und „Sofort ausführen“ wählen."),
        ("Frage einbauen", "Neue leere Automation. Aktion „Aus Menü auswählen“ hinzufügen, mit den zwei Punkten „Kurz durchatmen“ und „Weiter“."),
        ("EsroNote öffnen", "Unter „Kurz durchatmen“ die Aktion „URLs öffnen“ einfügen und die Adresse unten einsetzen. Unter „Weiter“ bleibt es leer."),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Dein iPhone fragt beim Öffnen der App kurz nach. Entscheidest du dich fürs Durchatmen, öffnet sich EsroNote mit einem Atemzug und deiner nächsten Aufgabe.")
                        .foregroundStyle(.secondary)
                    ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 12) {
                            Text("\(index + 1)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(Esro.indigo, in: Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                Text(step.0).font(.headline)
                                Text(step.1).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    HStack {
                        Text(PauseRequest.url)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                        Spacer()
                        Button(copied ? "Kopiert" : "Kopieren", systemImage: copied ? "checkmark" : "doc.on.doc") {
                            UIPasteboard.general.string = PauseRequest.url
                            copied = true
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(12)
                    .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Text("Die Namen in der Kurzbefehle-App können je nach iOS-Version leicht anders heißen.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button {
                        showTest = true
                    } label: {
                        Label("Pause ausprobieren", systemImage: "wind").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Esro.indigo)
                    .controlSize(.large)
                }
                .padding(20)
            }
            .navigationTitle("Pause vor dem Scrollen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .fullScreenCover(isPresented: $showTest) {
                PauseView(study: study)
            }
        }
    }
}
