import Foundation
import InkCore
import InkSync
import Observation

/// Daten der Bibliothek: Planeten (Ordner), Monde (Unterordner), Notizbücher.
/// Alles liegt zuerst lokal auf dem Gerät (FileSyncStore) und wird im
/// Hintergrund mit Supabase abgeglichen.
@MainActor
@Observable
final class LibraryModel {
    enum SyncState: Equatable {
        case idle(Date?)
        case syncing
        case offline

        var title: String {
            switch self {
            case .idle: "Synchronisiert"
            case .syncing: "Synchronisiere …"
            case .offline: "Offline"
            }
        }
    }

    private(set) var folders: [Folder] = []
    private(set) var notebooks: [Notebook] = []
    private(set) var deletedFolders: [Folder] = []
    private(set) var deletedNotebooks: [Notebook] = []
    private(set) var syncState: SyncState = .idle(nil)
    private(set) var lastSyncError: String?

    let userID: UUID

    private let folderStore: FileSyncStore<Folder>
    private let notebookStore: FileSyncStore<Notebook>
    private let folderEngine: SyncEngine<Folder>
    private let notebookEngine: SyncEngine<Notebook>
    private var scheduler: SyncScheduler?
    private var observers: [Task<Void, Never>] = []

    init(backend: Backend, userID: UUID) {
        self.userID = userID
        // Eine Datei pro Benutzer und Tabelle – so mischen sich Accounts nie.
        let directory = URL.applicationSupportDirectory
            .appending(path: "Sync")
            .appending(path: userID.lowercasedString)
        folderStore = FileSyncStore<Folder>(fileURL: directory.appending(path: "folders.json"))
        notebookStore = FileSyncStore<Notebook>(fileURL: directory.appending(path: "notebooks.json"))
        folderEngine = SyncEngine(store: folderStore, remote: SupabaseRemoteTable<Folder>(backend: backend))
        notebookEngine = SyncEngine(store: notebookStore, remote: SupabaseRemoteTable<Notebook>(backend: backend))
        scheduler = SyncScheduler { [weak self] in
            await self?.runSync()
        }
    }

    /// Lokalen Stand anzeigen, dann einmal synchronisieren.
    func start() async {
        guard observers.isEmpty else { return }
        observers.append(Task { [weak self, folderStore] in
            for await entries in folderStore.observe() {
                self?.apply(folders: entries.map(\.record))
            }
        })
        observers.append(Task { [weak self, notebookStore] in
            for await entries in notebookStore.observe() {
                self?.apply(notebooks: entries.map(\.record))
            }
        })
        await scheduler?.syncNow()
    }

    func syncNow() {
        Task { await scheduler?.syncNow() }
    }

    // MARK: Abfragen

    /// Oberste Ebene. Monde, deren Planet fehlt, zählen auch als Planet.
    var planets: [Folder] {
        let ids = Set(folders.map(\.id))
        return folders.filter { folder in
            guard let parent = folder.parentID else { return true }
            return !ids.contains(parent)
        }
    }

    func moons(of planetID: UUID) -> [Folder] {
        folders.filter { $0.parentID == planetID }
    }

    /// Alle Ordner in Anzeige-Reihenfolge (Planet, dann seine Monde).
    var folderChoices: [Folder] {
        planets.flatMap { [$0] + moons(of: $0.id) }
    }
    func folder(_ id: UUID) -> Folder? {
        folders.first { $0.id == id }
    }

    func notebook(_ id: UUID) -> Notebook? {
        notebooks.first { $0.id == id }
    }

    func notebooks(in folderID: UUID) -> [Notebook] {
        notebooks.filter { $0.folderID == folderID }
    }

    /// Notizbücher auf dem Planeten und all seinen Monden.
    func notebookCount(inPlanet planetID: UUID) -> Int {
        let ids = Set([planetID] + moons(of: planetID).map(\.id))
        return notebooks.filter { $0.folderID.map(ids.contains) ?? false }.count
    }

    var recent: [Notebook] {
        notebooks
            .filter { $0.lastOpenedAt != nil }
            .sorted { ($0.lastOpenedAt ?? .distantPast) > ($1.lastOpenedAt ?? .distantPast) }
    }

    // MARK: Ändern

    func createFolder(name: String, planet: PlanetKind, parentID: UUID?) {
        let siblings = folders.filter { $0.parentID == parentID }
        let folder = Folder(
            ownerID: userID,
            parentID: parentID,
            name: Self.cleaned(name, fallback: parentID == nil ? "Neuer Planet" : "Neuer Mond"),
            sortIndex: SortIndex.between(siblings.map(\.sortIndex).max(), nil),
            icon: planet.iconValue
        )
        save(folder, in: folderStore)
    }

    func createNotebook(title: String, cover: CoverStyle, paper: PaperTemplate, folderID: UUID?) {
        let notebook = Notebook(
            ownerID: userID,
            folderID: folderID,
            title: Self.cleaned(title, fallback: "Neues Notizbuch"),
            coverStyle: cover.rawValue,
            paperTemplate: paper.rawValue,
            sortIndex: SortIndex.between(notebooks.map(\.sortIndex).max(), nil)
        )
        save(notebook, in: notebookStore)
    }

    /// In den Papierkorb – samt Monden und allen Notizbüchern darauf.
    func delete(_ folder: Folder) {
        let ids = Set([folder.id] + moons(of: folder.id).map(\.id))
        for item in folders where ids.contains(item.id) {
            var deleted = item
            deleted.softDelete()
            save(deleted, in: folderStore)
        }
        for item in notebooks where item.folderID.map(ids.contains) ?? false {
            var deleted = item
            deleted.softDelete()
            save(deleted, in: notebookStore)
        }
    }

    func delete(_ notebook: Notebook) {
        var deleted = notebook
        deleted.softDelete()
        save(deleted, in: notebookStore)
    }

    func restore(_ folder: Folder) {
        var restored = folder
        restored.restore()
        if let parent = restored.parentID, self.folder(parent) == nil {
            restored.parentID = nil // Planet ist weg → wird selbst zum Planeten
        }
        save(restored, in: folderStore)
    }

    func restore(_ notebook: Notebook) {
        var restored = notebook
        restored.restore()
        if let folderID = restored.folderID, folder(folderID) == nil {
            restored.folderID = nil
        }
        save(restored, in: notebookStore)
    }

    func markOpened(_ notebook: Notebook) {
        var opened = notebook
        opened.lastOpenedAt = Date()
        opened.touch()
        save(opened, in: notebookStore)
    }

    // MARK: Intern

    private func save<R: SyncableRecord>(_ record: R, in store: FileSyncStore<R>) {
        Task {
            do {
                try await store.saveLocal(record)
                await scheduler?.request()
            } catch {
                lastSyncError = "Speichern: \(error.localizedDescription)"
            }
        }
    }

    private func runSync() async {
        syncState = .syncing
        do {
            // Ordner zuerst: Notizbücher verweisen auf sie.
            let folderReport = try await folderEngine.sync()
            let notebookReport = try await notebookEngine.sync()
            let failures = Array(folderReport.failures.values) + Array(notebookReport.failures.values)
            lastSyncError = failures.first
            syncState = failures.isEmpty ? .idle(Date()) : .offline
        } catch {
            lastSyncError = error.localizedDescription
            syncState = .offline
        }
    }

    private func apply(folders all: [Folder]) {
        let sorted = all.sorted { ($0.sortIndex, $0.createdAt) < ($1.sortIndex, $1.createdAt) }
        folders = sorted.filter { !$0.isDeleted }
        deletedFolders = sorted.filter(\.isDeleted)
    }

    private func apply(notebooks all: [Notebook]) {
        let sorted = all.sorted { $0.clientUpdatedAt > $1.clientUpdatedAt }
        notebooks = sorted.filter { !$0.isDeleted }
        deletedNotebooks = sorted.filter(\.isDeleted)
    }

    private static func cleaned(_ text: String, fallback: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : String(trimmed.prefix(200))
    }
}
