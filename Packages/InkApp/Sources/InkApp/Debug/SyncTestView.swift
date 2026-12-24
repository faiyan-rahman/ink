import InkCore
import InkSync
import SwiftUI

/// Debug: Sync-Engine gegen Supabase ausprobieren (Tabelle "folders").
/// Orange Pfeil = nur lokal geändert, grüner Haken = auf dem Server.
/// "Lokal leeren" spielt ein zweites Gerät: danach holt "Sync" alles zurück.
struct SyncTestView: View {
    let backend: Backend
    let userID: UUID

    @State private var store = InMemorySyncStore<Folder>()
    @State private var entries: [LocalEntry<Folder>] = []
    @State private var status = "„Neu“ legt einen Ordner lokal an, „Sync“ lädt hoch."
    @State private var isBusy = false

    private var engine: SyncEngine<Folder> {
        SyncEngine(store: store, remote: SupabaseRemoteTable<Folder>(backend: backend))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(status).font(.footnote)
                }
                Section("Lokal (\(entries.count)) – antippen zum Umbenennen") {
                    ForEach(entries, id: \.record.id) { entry in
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
                        .onTapGesture {
                            run { await rename(entry.record) }
                        }
                    }
                }
            }
            .navigationTitle("Sync-Test")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Neu", systemImage: "folder.badge.plus") { run(addFolder) }
                    Button("Sync", systemImage: "arrow.triangle.2.circlepath") { run(sync) }
                    Button("Lokal leeren", systemImage: "trash") { run(resetLocal) }
                }
            }
            .disabled(isBusy)
            .task { await reload() }
        }
    }

    private func run(_ action: @escaping @MainActor () async -> Void) {
        isBusy = true
        Task {
            await action()
            isBusy = false
        }
    }

    private func addFolder() async {
        let last = entries.map(\.record.sortIndex).max()
        let folder = Folder(
            ownerID: userID,
            name: "Ordner \(entries.count + 1)",
            sortIndex: SortIndex.between(last, nil)
        )
        do {
            try await store.saveLocal(folder)
            status = "Lokal angelegt – noch nicht hochgeladen."
        } catch {
            status = "❌ \(error.localizedDescription)"
        }
        await reload()
    }

    private func rename(_ folder: Folder) async {
        var changed = folder
        changed.name = folder.name + " ✎"
        changed.touch()
        do {
            try await store.saveLocal(changed)
            status = "Umbenannt – noch nicht hochgeladen."
        } catch {
            status = "❌ \(error.localizedDescription)"
        }
        await reload()
    }

    private func sync() async {
        do {
            let report = try await engine.sync()
            if let firstError = report.failures.values.first {
                status = "⚠️  \(report.failures.count) Fehler: \(firstError)"
            } else {
                status = "✅ Hochgeladen: \(report.pushed), Server gewann: \(report.serverWon), empfangen: \(report.received)"
            }
        } catch {
            status = "❌ Sync: \(error.localizedDescription)"
        }
        await reload()
    }

    private func resetLocal() async {
        store = InMemorySyncStore<Folder>()
        status = "Lokal geleert (wie ein neues Gerät). Jetzt „Sync“."
        await reload()
    }

    private func reload() async {
        entries = await store.allEntries()
            .filter { !$0.record.isDeleted }
            .sorted { $0.record.sortIndex < $1.record.sortIndex }
    }
}