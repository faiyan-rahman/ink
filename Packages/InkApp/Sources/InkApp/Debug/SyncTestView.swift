
import InkCore
import InkSync
import SwiftUI

/// Debug: Sync gegen Supabase (Tabelle "folders"). Die Ordner liegen jetzt
/// dauerhaft auf dem Gerät, und der Sync läuft automatisch.
/// Orange Pfeil = nur lokal, grüner Haken = auf dem Server.
struct SyncTestView: View {
    let backend: Backend
    let userID: UUID

    @State private var model: SyncTestModel?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    SyncTestList(model: model)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Sync-Test")
        }
        .task {
            if model == nil {
                let created = SyncTestModel(backend: backend, userID: userID)
                model = created
                await created.start()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // App kommt wieder nach vorne → gleich synchronisieren.
            if phase == .active { model?.syncNow() }
        }
    }
}

private struct SyncTestList: View {
    let model: SyncTestModel

    var body: some View {
        List {
            Section {
                Text(model.status).font(.footnote)
            }
            Section("Lokal (\(model.entries.count)) – antippen zum Umbenennen") {
                ForEach(model.entries, id: \.record.id) { entry in
                    HStack {
                        Text(entry.record.name)
                        Spacer()
                        Text("v\(entry.record.version)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        Image(systemName: entry.isDirty ? "arrow.up.circle" : "checkmark.circle")
                            .foregroundStyle(entry.isDirty ? Color.orange : Color.green)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { model.rename(entry.record) }
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Neu", systemImage: "folder.badge.plus") { model.addFolder() }
                Button("Sync", systemImage: "arrow.triangle.2.circlepath") { model.syncNow() }
                Button("Lokal leeren", systemImage: "trash") { model.resetLocal() }
            }
        }
    }
}

/// Hält Speicher, Sync-Engine und Zeitplan für den Test.
@MainActor
@Observable
final class SyncTestModel {
    private(set) var entries: [LocalEntry<Folder>] = []
    private(set) var status = "Lädt …"

    private let userID: UUID
    private let store: FileSyncStore<Folder>
    private let engine: SyncEngine<Folder>
    private var scheduler: SyncScheduler?
    private var observer: Task<Void, Never>?

    init(backend: Backend, userID: UUID) {
        self.userID = userID
        // Eine Datei pro Benutzer und Tabelle – so mischen sich Accounts nie.
        let url = URL.applicationSupportDirectory
            .appending(path: "Sync")
            .appending(path: userID.lowercasedString)
            .appending(path: "synctest-folders.json")
        store = FileSyncStore<Folder>(fileURL: url)
        engine = SyncEngine(store: store, remote: SupabaseRemoteTable<Folder>(backend: backend))
        scheduler = SyncScheduler { [weak self] in
            await self?.runSync()
        }
    }

    /// Gespeicherten Stand anzeigen und einmal synchronisieren.
    func start() async {
        observer = Task { [weak self, store] in
            for await all in store.observe() {
                self?.show(all)
            }
        }
        await scheduler?.syncNow()
    }

    func syncNow() {
        Task { await scheduler?.syncNow() }
    }

    func addFolder() {
        let last = entries.map(\.record.sortIndex).max()
        let folder = Folder(
            ownerID: userID,
            name: "Ordner \(entries.count + 1)",
            sortIndex: SortIndex.between(last, nil)
        )
        save(folder)
    }

    func rename(_ folder: Folder) {
        var changed = folder
        changed.name = folder.name + " ✎"
        changed.touch()
        save(changed)
    }

    func resetLocal() {
        Task {
            do {
                try await store.removeAll()
                status = "Lokal geleert (wie ein neues Gerät) – Sync holt alles zurück …"
                await scheduler?.syncNow()
            } catch {
                status = "❌ \(error.localizedDescription)"
            }
        }
    }

    private func save(_ folder: Folder) {
        Task {
            do {
                try await store.saveLocal(folder)
                status = "Lokal gespeichert – Sync in 2 Sekunden …"
                await scheduler?.request()
            } catch {
                status = "❌ Speichern: \(error.localizedDescription)"
            }
        }
    }

    private func runSync() async {
        status = "Synchronisiere …"
        do {
            let report = try await engine.sync()
            let time = Date().formatted(date: .omitted, time: .standard)
            if let firstError = report.failures.values.first {
                status = "⚠️  \(time): \(report.failures.count) Fehler – \(firstError)"
            } else {
                status = "✅ \(time) – hoch: \(report.pushed), Server gewann: \(report.serverWon), empfangen: \(report.received)"
            }
        } catch {
            status = "❌ Sync (offline?): \(error.localizedDescription)"
        }
    }

    private func show(_ all: [LocalEntry<Folder>]) {
        entries = all
            .filter { !$0.record.isDeleted }
            .sorted { $0.record.sortIndex < $1.record.sortIndex }
    }
}