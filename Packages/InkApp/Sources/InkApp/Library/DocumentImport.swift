import InkCore
import PDFKit
import UIKit
import UniformTypeIdentifiers
import WebKit

/// Was sich importieren lässt. Word und Text werden dabei zu einer PDF.
enum ImportableTypes {
    static let word = ["docx", "doc", "rtf", "txt"]

    static var all: [UTType] {
        var types: [UTType] = [.pdf, .rtf, .plainText]
        for identifier in ["org.openxmlformats.wordprocessingml.document", "com.microsoft.word.doc"] {
            if let type = UTType(identifier) { types.append(type) }
        }
        return types
    }
}

enum DocumentImportError: LocalizedError {
    case locked
    case unreadable
    case empty
    case tooLarge
    case wordFailed

    var errorDescription: String? {
        switch self {
        case .locked:
            "Die PDF ist mit einem Passwort geschützt. Entferne den Schutz und importiere sie erneut."
        case .unreadable:
            "Die Datei konnte nicht gelesen werden. Vielleicht ist sie beschädigt."
        case .empty:
            "Die PDF enthält keine Seiten."
        case .tooLarge:
            "Die Datei ist größer als 200 MB."
        case .wordFailed:
            "Diese Datei ließ sich nicht umwandeln. Speichere sie in Word als PDF und importiere die PDF."
        }
    }
}

/// Word, RTF oder Text zu PDF, direkt auf dem iPad: Der eingebaute Web-Baustein
/// kann diese Formate anzeigen, und was er anzeigt, lässt sich seitenweise drucken.
/// Das Layout kann dabei etwas vom Original in Word abweichen.
@MainActor
final class WordToPDFConverter: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var continuation: CheckedContinuation<Void, any Error>?

    /// Wandelt die Datei um und gibt die fertige PDF zurück.
    func convert(_ url: URL) async throws -> URL {
        let paper = CGRect(x: 0, y: 0, width: 595, height: 842)
        let view = WKWebView(frame: paper)
        view.navigationDelegate = self
        view.alpha = 0.01
        webView = view
        // Manche Inhalte rendern nur in einem Fenster, sichtbar ist das nicht.
        keyWindow()?.addSubview(view)
        defer {
            view.removeFromSuperview()
            webView = nil
        }

        try await loadWithTimeout(url, in: view)
        // Nach "fertig geladen" baut die Ansicht das Layout noch zu Ende.
        try await Task.sleep(for: .milliseconds(900))

        let renderer = UIPrintPageRenderer()
        renderer.addPrintFormatter(view.viewPrintFormatter(), startingAtPageAt: 0)
        renderer.setValue(NSValue(cgRect: paper), forKey: "paperRect")
        renderer.setValue(NSValue(cgRect: paper.insetBy(dx: 36, dy: 36)), forKey: "printableRect")
        let count = renderer.numberOfPages
        guard count > 0 else { throw DocumentImportError.wordFailed }
        renderer.prepare(forDrawingPages: NSRange(location: 0, length: count))

        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".pdf")
        try UIGraphicsPDFRenderer(bounds: paper).writePDF(to: output) { context in
            for index in 0..<count {
                context.beginPage()
                renderer.drawPage(at: index, in: paper)
            }
        }
        // Eine PDF ohne jeden Text heißt hier fast immer: Umwandlung gescheitert.
        guard let result = PDFDocument(url: output), let text = result.string,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw DocumentImportError.wordFailed }
        return output
    }

    private func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }

    private func loadWithTimeout(_ url: URL, in view: WKWebView) async throws {
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            self?.finish(.failure(DocumentImportError.wordFailed))
        }
        defer { timeout.cancel() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            self.continuation = continuation
            view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    private func finish(_ result: Result<Void, any Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(.success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        finish(.failure(DocumentImportError.wordFailed))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        finish(.failure(DocumentImportError.wordFailed))
    }
}

extension LibraryModel {
    /// Importiert Dateien aus der Dateien-App oder von „Öffnen in …“.
    /// Ergebnis: das Notizbuch der zuletzt importierten Datei. Fehler landen in `importError`.
    func importDocuments(_ urls: [URL], folderID: UUID?) async -> UUID? {
        var last: UUID?
        var failures: [String] = []
        for (index, url) in urls.enumerated() {
            setImportStatus(urls.count > 1
                ? "Importiere \(index + 1) von \(urls.count) …"
                : "\(url.lastPathComponent) wird importiert …")
            do {
                last = try await importDocument(url, folderID: folderID)
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        setImportStatus(nil)
        if !failures.isEmpty { setImportError(failures.joined(separator: "\n\n")) }
        return last
    }

    private func importDocument(_ url: URL, folderID: UUID?) async throws -> UUID {
        // Dateien von außen dürfen nur kurz gelesen werden, also zuerst kopieren.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appendingPathComponent(url.lastPathComponent)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.copyItem(at: url, to: copy)
        }.value

        let fileExtension = url.pathExtension.lowercased()
        if ImportableTypes.word.contains(fileExtension) {
            let converted = try await WordToPDFConverter().convert(copy)
            defer { try? FileManager.default.removeItem(at: converted) }
            let name = (url.lastPathComponent as NSString).deletingPathExtension + ".pdf"
            return try await importPDF(at: converted, fileName: name, folderID: folderID)
        }
        return try await importPDF(at: copy, fileName: url.lastPathComponent, folderID: folderID)
    }
}
