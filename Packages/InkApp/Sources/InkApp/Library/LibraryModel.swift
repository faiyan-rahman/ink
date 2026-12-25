import Foundation
import InkCore
import InkSync
import Observation
import UIKit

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
    /// Seiten aller Notizbücher (ohne gelöschte), nach Reihenfolge sortiert.
    private(set) var pages: [Page] = []
    private(set) var syncState: SyncState = .idle(nil)
    private(set) var lastSyncError: String?
    /// So viele Seiten sind mit ihrer Handschrift in der Cloud.
    private(set) var backupSafePages = 0
    /// So viele Seiten konnten beim letzten Lauf nicht gesichert werden.
    private(set) var backupWaitingPages = 0
    private(set) var lastBackupDate: Date?
    private(set) var lastBackupError: String?
    /// Datei einer Seite wurde aus der Cloud ersetzt (der offene Editor lädt neu).
    @ObservationIgnored var onPageFileChanged: (@MainActor (UUID) -> Void)?
    /// Welches Notizbuch `onPageFileChanged` gesetzt hat. Beim Tab-Wechsel erscheint
    /// das neue Notizbuch, bevor das alte ganz weg ist – das alte darf es nicht löschen.
    @ObservationIgnored var pageFileObserver: UUID?
    private(set) var tabs = OpenTabs()
    /// Die eigenen, ausgeschnittenen Sticker.
    private(set) var stickers: [StickerLibrary.Item] = []
    /// Notizbücher, die aus einer PDF entstanden sind.
    private(set) var pdfNotebookIDs: Set<UUID> = []
    private(set) var importStatus: String?
    private(set) var importError: String?
    /// Darf Sammelstücke für alle Benutzer veröffentlichen.
    private(set) var isAppAdmin = false

    let userID: UUID
    /// Live-Verbindung zu den anderen eigenen Geräten.
    let live: LiveSession
    /// Lernkarten, Tagesaufgaben, Gewohnheiten.
    let study: StudyModel

    private let folderStore: FileSyncStore<Folder>
    private let notebookStore: FileSyncStore<Notebook>
    private let folderEngine: SyncEngine<Folder>
    private let notebookEngine: SyncEngine<Notebook>
    private let pageStore: FileSyncStore<Page>
    private let pageEngine: SyncEngine<Page>
    private let backup: PageBackup
    private let images: ImageAssetStore
    private let backend: Backend
    private let pdfRecordStore: FileSyncStore<PDFDocumentRecord>
    private let pdfRecordEngine: SyncEngine<PDFDocumentRecord>
    private let pdfFiles: PDFFileStore
    @ObservationIgnored private var backupDelay: Task<Void, Never>?
    @ObservationIgnored private var pagesLoaded = false
    @ObservationIgnored private var waitingForPages: Set<UUID> = []
    private var scheduler: SyncScheduler?
    private var observers: [Task<Void, Never>] = []

    init(backend: Backend, userID: UUID) {
        self.userID = userID
        self.backend = backend
        live = LiveSession(backend: backend, userID: userID)
        // Eine Datei pro Benutzer und Tabelle – so mischen sich Accounts nie.
        let directory = URL.applicationSupportDirectory
            .appending(path: "Sync")
            .appending(path: userID.lowercasedString)
        study = StudyModel(backend: backend, userID: userID, directory: directory)
        folderStore = FileSyncStore<Folder>(fileURL: directory.appending(path: "folders.json"))
        notebookStore = FileSyncStore<Notebook>(fileURL: directory.appending(path: "notebooks.json"))
        folderEngine = SyncEngine(store: folderStore, remote: SupabaseRemoteTable<Folder>(backend: backend))
        notebookEngine = SyncEngine(store: notebookStore, remote: SupabaseRemoteTable<Notebook>(backend: backend))
        pageStore = FileSyncStore<Page>(fileURL: directory.appending(path: "pages.json"))
        pageEngine = SyncEngine(store: pageStore, remote: SupabaseRemoteTable<Page>(backend: backend))
        backup = PageBackup(
            blobs: SupabaseBlobStore(backend: backend),
            manifestURL: directory.appending(path: "page-backup.json"))
        images = ImageAssetStore(
            blobs: SupabaseBlobStore(backend: backend),
            ownerID: userID,
            directory: directory.appending(path: "images"))
        PageImages.shared.store = images
        pdfRecordStore = FileSyncStore<PDFDocumentRecord>(fileURL: directory.appending(path: "pdf_documents.json"))
        pdfRecordEngine = SyncEngine(store: pdfRecordStore, remote: SupabaseRemoteTable<PDFDocumentRecord>(backend: backend))
        pdfFiles = PDFFileStore(
            blobs: SupabaseBlobStore(backend: backend),
            ownerID: userID,
            directory: directory.appending(path: "pdfs"))
        PDFFiles.shared.store = pdfFiles
        if let data = UserDefaults.standard.data(forKey: Self.tabsKey(userID)),
           let stored = try? JSONDecoder().decode(OpenTabs.self, from: data) {
            tabs = stored
        }
        scheduler = SyncScheduler { [weak self] in
            await self?.runSync()
        }
    }

    /// Lokalen Stand anzeigen, dann einmal synchronisieren.
    func start() async {
        guard observers.isEmpty else { return }
        live.onNeedsSync = { [weak self] in self?.requestSync() }
        study.onChange = { [weak self] in self?.requestSync() }
        study.onCollectiblesChange = { [weak self] items in self?.shareCatalogOwners(items) }
        // Im Hintergrund: Ohne Netz darf die Bibliothek darauf nicht warten.
        Task { [weak self, backend, userID] in
            let isAdmin = await AppAdmin.isAdmin(userID, backend: backend)
            self?.isAppAdmin = isAdmin
            self?.study.isAppAdmin = isAdmin
        }
        study.start()
        live.resume()
        stickers = await images.stickers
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
        observers.append(Task { [weak self, pageStore] in
            for await entries in pageStore.observe() {
                self?.apply(pages: entries.map(\.record))
            }
        })
        await scheduler?.syncNow()
    }

    /// Wie `syncNow`, fasst aber mehrere Anstöße kurz hintereinander zusammen.
    func requestSync() {
        Task { await scheduler?.request() }
    }

    /// Text für die Geräteliste, z. B. „schreibt in Mathe“.
    func describe(_ position: LivePosition) -> String {
        guard let id = position.notebookID else { return "In der Bibliothek" }
        guard let notebook = notebook(id) else { return "In einem neuen Notizbuch" }
        let title = notebook.title.isEmpty ? "Ohne Titel" : notebook.title
        return (position.isWriting ? "Schreibt in " : "Liest ") + title
    }

    func syncNow() {
        Task { await scheduler?.syncNow() }
    }

    /// Eine Seite wurde auf dem Gerät gespeichert. Beim Schreiben warten, bis
    /// eine Pause entsteht; Schließen und App-Wechsel sichern sofort.
    func pageSaved() {
        backupDelay?.cancel()
        backupDelay = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled else { return }
            self?.syncNow()
        }
    }

    // MARK: Gemeinsamer Katalog

    /// Bilder fremder Katalog-Stücke liegen im Ordner ihres Besitzers.
    private func shareCatalogOwners(_ items: [Collectible]) {
        var owners: [UUID: UUID] = [:]
        for item in items where item.isPublished && item.ownerID != userID {
            owners[item.imageID] = item.ownerID
        }
        let images = images
        Task {
            await images.setSharedOwners(owners)
            PageImages.shared.retryMissing()
        }
    }

    // MARK: PDFs

    var pdfNotebooks: [Notebook] {
        notebooks.filter { pdfNotebookIDs.contains($0.id) }
    }

    /// Erste PDF-Seite eines Notizbuchs, für die Vorschau in der Bibliothek.
    func firstPDFPage(of notebookID: UUID) -> PDFPageRef? {
        guard pdfNotebookIDs.contains(notebookID) else { return nil }
        return pages.first { $0.notebookID == notebookID && $0.pdfRef != nil }?.pdfRef
    }

    /// PDFs, die nur in der Cloud liegen, auf das Gerät holen.
    func loadPDFs(_ ids: Set<UUID>) async {
        for id in ids {
            _ = try? await pdfFiles.fetch(id)
        }
    }

    func setImportStatus(_ status: String?) {
        importStatus = status
    }

    func setImportError(_ error: String?) {
        importError = error
    }

    /// Legt Dokument, Notizbuch und Seiten an. Gibt das Notizbuch zurück.
    func importPDF(at url: URL, fileName: String, folderID: UUID?) async throws -> UUID {
        let inspection = await Task.detached(priority: .userInitiated) { PDFRendering.inspect(url) }.value
        guard let inspection else { throw DocumentImportError.unreadable }
        guard !inspection.isLocked else { throw DocumentImportError.locked }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0

        let plan: PDFImportPlan
        do {
            plan = try PDFImportPlan(
                ownerID: userID,
                fileName: fileName,
                byteSize: Int64(size),
                pageSizes: inspection.pageSizes,
                folderID: folderID,
                sortIndex: SortIndex.between(notebooks.map(\.sortIndex).max(), nil))
        } catch PDFImportPlan.PlanError.noPages {
            throw DocumentImportError.empty
        } catch PDFImportPlan.PlanError.tooLarge {
            throw DocumentImportError.tooLarge
        }

        do {
            try await pdfFiles.add(fileAt: url, id: plan.record.id)
        } catch {
            throw DocumentImportError.unreadable
        }
        // Erst die Datei, dann die Einträge: Scheitert etwas, bleibt kein Notizbuch ohne PDF zurück.
        try await pdfRecordStore.saveLocal(plan.record)
        try await pageStore.saveLocal(all: plan.pages)
        try await notebookStore.saveLocal(plan.notebook)

        // Sofort sichtbar. Ohne diese Seiten hielte das Öffnen das Notizbuch für leer
        // und legte ein Deckblatt an.
        pages = (pages + plan.pages).sorted { $0.sortIndex < $1.sortIndex }
        pdfNotebookIDs.insert(plan.notebook.id)
        notebooks.insert(plan.notebook, at: 0)
        await scheduler?.request()
        return plan.notebook.id
    }

    // MARK: Bilder und eigene Sticker

    /// Bild auf dem Gerät ablegen. Der nächste Abgleich sichert es.
    func addImage(_ data: Data) async -> UUID? {
        do {
            let id = try await images.add(data)
            pageSaved()
            return id
        } catch {
            lastBackupError = "Bild speichern: \(error)"
            return nil
        }
    }

    /// Bilder, die nur in der Cloud liegen, auf das Gerät holen.
    func loadImages(_ ids: Set<UUID>) async {
        for id in ids {
            _ = try? await images.fetch(id)
        }
    }

    /// Bild für die Anzeige; fehlt es auf dem Gerät, kommt es aus der Cloud.
    func loadedImage(_ id: UUID) async -> UIImage? {
        if let image = PageImages.shared.image(id) { return image }
        _ = try? await images.fetch(id)
        return PageImages.shared.image(id)
    }

    /// Ausgeschnittenes Bild als eigenen Sticker merken.
    func saveSticker(_ data: Data) async -> StickerLibrary.Item? {
        guard let id = await addImage(data), let image = PageImages.shared.image(id), image.size.width > 0 else { return nil }
        let item = StickerLibrary.Item(id: id, aspect: Double(image.size.height / image.size.width))
        do {
            try await images.addSticker(item)
        } catch {
            lastBackupError = "Sticker speichern: \(error)"
        }
        stickers = await images.stickers
        return item
    }

    func removeSticker(_ id: UUID) {
        Task {
            try? await images.removeSticker(id)
            stickers = await images.stickers
            pageSaved()
        }
    }

    // MARK: Tabs

    private static func tabsKey(_ userID: UUID) -> String {
        "esro.tabs." + userID.lowercasedString
    }

    private func saveTabs() {
        if let data = try? JSONEncoder().encode(tabs) {
            UserDefaults.standard.set(data, forKey: Self.tabsKey(userID))
        }
    }

    /// Offene Notizbücher, ohne gelöschte.
    var tabNotebooks: [Notebook] {
        tabs.ids.compactMap { notebook($0) }
    }

    /// Zuletzt benutzte Notizbücher, die gerade keinen Tab haben.
    var closedRecentNotebooks: [Notebook] {
        Array(recent.filter { !tabs.ids.contains($0.id) }.prefix(8))
    }

    func openTab(_ notebookID: UUID) {
        tabs.open(notebookID)
        saveTabs()
    }

    /// Gibt das Notizbuch zurück, zu dem gewechselt werden kann.
    func closeTab(_ notebookID: UUID) -> UUID? {
        tabs.keep(only: Set(notebooks.map(\.id)))
        let next = tabs.close(notebookID)
        saveTabs()
        return next
    }

    // MARK: Abfragen

    /// Oberste Ebene. Monde, deren Planet fehlt, zählen auch als Planet.
    var planets: [Folder] {
        let ids = Set(folders.map(\.id))
        let top = folders.filter { folder in
            guard let parent = folder.parentID else { return true }
            return !ids.contains(parent)
        }
        // Lieblingsplaneten zuerst, sonst bleibt die Reihenfolge.
        return top.filter(\.isFavorite) + top.filter { !$0.isFavorite }
    }

    var favoritePlanets: [Folder] {
        folders.filter(\.isFavorite)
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

    func setFavorite(_ favorite: Bool, on folder: Folder) {
        var updated = folder
        updated.isFavorite = favorite
        updated.touch()
        save(updated, in: folderStore)
    }

    func updateFolder(_ folder: Folder, name: String, planet: PlanetLook) {
        var updated = folder
        updated.name = Self.cleaned(name, fallback: folder.name)
        updated.icon = planet.iconValue
        updated.touch()
        save(updated, in: folderStore)
    }

    /// `coverValue`: Name eines Entwurfs oder `Notebook.coverValue(photoID:)`.
    func updateNotebook(_ notebook: Notebook, title: String, coverValue: String) {
        var updated = notebook
        updated.title = Self.cleaned(title, fallback: notebook.title)
        updated.coverStyle = coverValue
        updated.touch()
        save(updated, in: notebookStore)
    }

    func createFolder(name: String, planet: PlanetLook, parentID: UUID?) {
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

    func createNotebook(title: String, coverValue: String, paper: PaperSpec, folderID: UUID?) {
        let notebook = Notebook(
            ownerID: userID,
            folderID: folderID,
            title: Self.cleaned(title, fallback: "Neues Notizbuch"),
            coverStyle: coverValue,
            paperTemplate: paper.encoded,
            sortIndex: SortIndex.between(notebooks.map(\.sortIndex).max(), nil)
        )
        save(notebook, in: notebookStore)
        createStarterPages(for: notebook.id, paper: paper)
    }

    // MARK: Seiten

    /// Seiten eines Notizbuchs; die erste ist das Deckblatt.
    func pages(in notebookID: UUID) -> [Page] {
        pages.filter { $0.notebookID == notebookID }
    }

    func paper(for notebookID: UUID) -> PaperSpec {
        notebook(notebookID).map { PaperSpec(encoded: $0.paperTemplate) } ?? .default
    }

    /// Ältere Notizbücher haben noch keine Seiten – Deckblatt und erste Seite anlegen.
    func ensurePages(for notebookID: UUID) {
        guard pagesLoaded else {
            waitingForPages.insert(notebookID) // erst wenn die Seiten geladen sind
            return
        }
        guard pages(in: notebookID).isEmpty else { return }
        createStarterPages(for: notebookID, paper: paper(for: notebookID))
    }

    /// Neue Seite hinter `pageID` (oder am Ende). Gibt die ID der neuen Seite zurück.
    @discardableResult
    func addPage(to notebookID: UUID, after pageID: UUID?) -> UUID {
        let list = pages(in: notebookID)
        let spec = paper(for: notebookID)
        let sortIndex: Double
        if let pageID, let index = list.firstIndex(where: { $0.id == pageID }) {
            sortIndex = SortIndex.between(list[index].sortIndex, index + 1 < list.count ? list[index + 1].sortIndex : nil)
        } else {
            sortIndex = SortIndex.between(list.last?.sortIndex, nil)
        }
        let page = makePage(notebookID: notebookID, template: spec.encoded, spec: spec, sortIndex: sortIndex)
        pages.append(page) // sofort sichtbar, der Speicher meldet sich gleich danach
        pages.sort { $0.sortIndex < $1.sortIndex }
        save(page, in: pageStore)
        return page.id
    }

    func setBookmark(_ bookmarked: Bool, on page: Page) {
        update(page) { $0.isBookmarked = bookmarked }
    }

    func setSectionTitle(_ title: String, on page: Page) {
        update(page) { $0.sectionTitle = NotebookIndex.cleanedTitle(title) }
    }

    private func update(_ page: Page, _ change: (inout Page) -> Void) {
        var updated = page
        change(&updated)
        updated.touch()
        if let index = pages.firstIndex(where: { $0.id == page.id }) {
            pages[index] = updated // sofort sichtbar
        }
        save(updated, in: pageStore)
    }

    func deletePage(_ page: Page) {
        guard page.template != PaperSpec.coverTemplate else { return } // Deckblatt bleibt
        var deleted = page
        deleted.softDelete()
        pages.removeAll { $0.id == page.id }
        save(deleted, in: pageStore)
    }

    private func createStarterPages(for notebookID: UUID, paper: PaperSpec) {
        let cover = makePage(notebookID: notebookID, template: PaperSpec.coverTemplate, spec: paper, sortIndex: 0)
        let first = makePage(notebookID: notebookID, template: paper.encoded, spec: paper, sortIndex: SortIndex.step)
        pages.append(contentsOf: [cover, first])
        pages.sort { $0.sortIndex < $1.sortIndex }
        save(cover, in: pageStore)
        save(first, in: pageStore)
    }

    private func makePage(notebookID: UUID, template: String, spec: PaperSpec, sortIndex: Double) -> Page {
        let size = spec.pageSize
        return Page(ownerID: userID, notebookID: notebookID, sortIndex: sortIndex,
                    template: template, width: size.width, height: size.height)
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
        var pushed = 0
        do {
            // Reihenfolge wichtig: Ordner ← Notizbücher ← Seiten.
            let folderReport = try await folderEngine.sync()
            let notebookReport = try await notebookEngine.sync()
            let pdfReport = try await pdfRecordEngine.sync()
            let pageReport = try await pageEngine.sync() // Seiten verweisen auf Notizbücher und PDFs
            pushed = folderReport.pushed + notebookReport.pushed + pdfReport.pushed + pageReport.pushed
            let failures = Array(folderReport.failures.values) + Array(notebookReport.failures.values)
                + Array(pdfReport.failures.values) + Array(pageReport.failures.values)
            lastSyncError = failures.first
            syncState = failures.isEmpty ? .idle(Date()) : .offline
        } catch {
            lastSyncError = error.localizedDescription
            syncState = .offline
        }
        let studyPushed = await study.sync()
        pushed += studyPushed
        let uploaded = await runBackup() // auch offline: Fehler zeigen und später erneut versuchen
        // Die anderen Geräte holen sich das Neue sofort statt beim nächsten Öffnen.
        if pushed > 0 || uploaded { live.sendChanged() }
    }

    /// Handschrift sichern oder zurückholen. Liest die Seiten direkt aus dem
    /// Speicher, damit gerade empfangene Seiten (nach Neuinstallation) dabei sind.
    /// Ergebnis: Etwas Neues liegt jetzt in der Cloud.
    private func runBackup() async -> Bool {
        moveLegacyPages()
        let stored = await pageStore.allEntries().map(\.record).filter { !$0.isDeleted }
        let items = stored.map { page in
            PageBackupItem(
                page: page,
                fileURL: InkEditorModel.pageFileURL(notebookID: page.notebookID, pageID: page.id))
        }
        let report = await backup.run(items)

        for page in stored {
            guard let revision = report.revisions[page.id] else { continue }
            var updated = page
            updated.drawingPath = page.defaultDrawingPath.path
            updated.drawingRevision = revision
            updated.touch()
            save(updated, in: pageStore)
        }
        for pageID in report.changedOnDevice {
            onPageFileChanged?(pageID)
        }
        // Bilder gehören zur Sicherung: Ohne sie wäre eine wiederhergestellte Seite unvollständig.
        let imageReport = await images.uploadPending()
        let pdfFileReport = await pdfFiles.uploadPending()
        var libraryError: String?
        do {
            try await images.syncLibrary()
        } catch {
            libraryError = String(describing: error)
        }
        stickers = await images.stickers
        PageImages.shared.retryMissing()

        backupSafePages = report.safeCount
        backupWaitingPages = report.failures.count + imageReport.failures.count + pdfFileReport.failures.count
        lastBackupError = report.failures.values.first ?? imageReport.failures.values.first
            ?? pdfFileReport.failures.values.first ?? libraryError
        if backupWaitingPages == 0, libraryError == nil { lastBackupDate = Date() }
        return !report.uploaded.isEmpty || imageReport.uploaded > 0 || pdfFileReport.uploaded > 0
    }

    /// Notizbücher aus der Zeit vor den Seiten: Ihre Striche liegen in einer
    /// alten Datei, die sonst erst beim Öffnen umzieht und so nie gesichert würde.
    private func moveLegacyPages() {
        for notebook in notebooks where InkEditorModel.hasLegacyPage(notebookID: notebook.id) {
            ensurePages(for: notebook.id)
            let list = pages(in: notebook.id)
            if list.count > 1, InkEditorModel.moveLegacyPage(notebookID: notebook.id, to: list[1].id) {
                onPageFileChanged?(list[1].id) // falls diese Seite gerade offen ist
            }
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

    private func apply(pages all: [Page]) {
        pages = all.filter { !$0.isDeleted }.sorted { $0.sortIndex < $1.sortIndex }
        pdfNotebookIDs = Set(pages.filter { $0.pdfDocumentID != nil }.map(\.notebookID))
        if !pagesLoaded {
            pagesLoaded = true
            let waiting = waitingForPages
            waitingForPages = []
            for notebookID in waiting { ensurePages(for: notebookID) }
        }
    }

    private static func cleaned(_ text: String, fallback: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : String(trimmed.prefix(200))
    }
}
