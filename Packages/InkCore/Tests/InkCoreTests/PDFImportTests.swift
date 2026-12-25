import Foundation
import Testing
@testable import InkCore

@Suite("PDF-Import")
struct PDFImportTests {
    private let pdf = Data("%PDF-1.7 Inhalt".utf8)

    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ink-pdf-tests-\(UUID().uuidString)")
    }

    private func tempFile(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ink-pdf-\(UUID().uuidString).pdf")
        try data.write(to: url)
        return url
    }

    @Test("Datei wird einmal hochgeladen und liegt unter dem Pfad des Dokuments")
    func uploadOnce() async throws {
        let blobs = InMemoryBlobStore()
        let store = PDFFileStore(blobs: blobs, ownerID: Fixture.userA, directory: folder())
        let id = UUID()
        try await store.add(fileAt: tempFile(pdf), id: id)

        #expect(await store.uploadPending().uploaded == 1)
        #expect(await store.uploadPending().uploaded == 0)
        #expect(await blobs.data(at: .pdf(ownerID: Fixture.userA, documentID: id)) == pdf)
    }

    @Test("Der Pfad passt zum Datensatz, sonst fände ein anderes Gerät die Datei nicht")
    func pathMatchesRecord() throws {
        let plan = try PDFImportPlan(
            ownerID: Fixture.userA, fileName: "Skript.pdf", byteSize: 10,
            pageSizes: [.init(width: 100, height: 200)], folderID: nil, sortIndex: 0)
        #expect(plan.record.storagePath == StoragePath.pdf(ownerID: Fixture.userA, documentID: plan.record.id).path)
    }

    @Test("Neuinstallation: die Datei kommt aus der Cloud zurück")
    func restore() async throws {
        let blobs = InMemoryBlobStore()
        let first = PDFFileStore(blobs: blobs, ownerID: Fixture.userA, directory: folder())
        let id = UUID()
        try await first.add(fileAt: tempFile(pdf), id: id)
        _ = await first.uploadPending()

        let fresh = PDFFileStore(blobs: blobs, ownerID: Fixture.userA, directory: folder())
        #expect(fresh.localURL(for: id) == nil)
        #expect(try await fresh.fetch(id))
        let url = try #require(fresh.localURL(for: id))
        #expect(try Data(contentsOf: url) == pdf)
        #expect(await fresh.uploadPending().uploaded == 0)
    }

    @Test("Fehlende Datei in der Cloud: nichts da, kein Fehler")
    func missingRemote() async throws {
        let store = PDFFileStore(blobs: InMemoryBlobStore(), ownerID: Fixture.userA, directory: folder())
        #expect(try await store.fetch(UUID()) == false)
    }

    @Test("Keine PDF: wird abgelehnt")
    func rejectsNonPDF() async throws {
        let store = PDFFileStore(blobs: InMemoryBlobStore(), ownerID: Fixture.userA, directory: folder())
        let file = try tempFile(Data("kein PDF".utf8))
        await #expect(throws: PDFFileStore.StoreError.notAPDF) {
            try await store.add(fileAt: file, id: UUID())
        }
    }

    @Test("Plan: jede PDF-Seite wird eine Seite in richtiger Reihenfolge und Größe")
    func plan() throws {
        let plan = try PDFImportPlan(
            ownerID: Fixture.userA, fileName: "Skript Analysis.pdf", byteSize: 1000,
            pageSizes: [.init(width: 595, height: 842), .init(width: 842, height: 595)],
            folderID: nil, sortIndex: 5, now: Fixture.t0)
        #expect(plan.notebook.title == "Skript Analysis")
        #expect(plan.record.pageCount == 2)
        #expect(plan.pages.map(\.pdfPageIndex) == [0, 1])
        #expect(plan.pages.allSatisfy { $0.pdfDocumentID == plan.record.id && $0.notebookID == plan.notebook.id })
        #expect(plan.pages[1].width == 842)
        #expect(plan.pages[0].sortIndex < plan.pages[1].sortIndex)
    }

    @Test("Plan: leere und zu große PDFs werden abgelehnt")
    func planRejects() {
        #expect(throws: PDFImportPlan.PlanError.noPages) {
            _ = try PDFImportPlan(
                ownerID: Fixture.userA, fileName: "a.pdf", byteSize: 1, pageSizes: [], folderID: nil, sortIndex: 0)
        }
        #expect(throws: PDFImportPlan.PlanError.tooLarge) {
            _ = try PDFImportPlan(
                ownerID: Fixture.userA, fileName: "a.pdf", byteSize: PDFImportPlan.maxBytes + 1,
                pageSizes: [.init(width: 1, height: 1)], folderID: nil, sortIndex: 0)
        }
    }

    @Test("Viele Seiten auf einmal speichern: alle da, alle warten auf den Upload")
    func saveMany() async throws {
        let url = folder().appendingPathComponent("pages.json")
        let store = FileSyncStore<Page>(fileURL: url)
        let notebookID = UUID()
        let pages = (0..<50).map { _ in Page(ownerID: Fixture.userA, notebookID: notebookID, now: Fixture.t0) }
        try await store.saveLocal(all: pages)

        let reopened = FileSyncStore<Page>(fileURL: url)
        #expect(await reopened.allEntries().count == 50)
        #expect(await reopened.dirtyEntries().count == 50)
    }

    @Test("Seitenzahlen mit Deckblatt")
    func labelsWithCover() {
        let pages = [Page(ownerID: Fixture.userA, notebookID: UUID(), template: PaperSpec.coverTemplate),
                     Page(ownerID: Fixture.userA, notebookID: UUID()),
                     Page(ownerID: Fixture.userA, notebookID: UUID())]
        #expect(NotebookIndex.pageLabel(index: 0, pages: pages) == "Deckblatt")
        #expect(NotebookIndex.pageLabel(index: 2, pages: pages) == "Seite 2 von 2")
    }

    @Test("Seitenzahlen ohne Deckblatt: PDF-Seite 1 ist Seite 1")
    func labelsWithoutCover() {
        var first = Page(ownerID: Fixture.userA, notebookID: UUID())
        first.isBookmarked = true
        let pages = [first, Page(ownerID: Fixture.userA, notebookID: UUID())]
        #expect(NotebookIndex.pageLabel(index: 0, pages: pages) == "Seite 1 von 2")
        #expect(NotebookIndex.bookmarks(in: pages).map(\.pageNumber) == [1])
        #expect(NotebookIndex.bookmarks(in: pages).map(\.label) == ["Seite 1"])
    }
}
