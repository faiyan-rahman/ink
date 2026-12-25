import InkCore
import PDFKit
import SwiftUI
import UIKit

/// Welche Seite welcher PDF unter einer Notizseite liegt.
struct PDFPageRef: Equatable, Hashable {
    let documentID: UUID
    let pageIndex: Int
}

extension Page {
    var pdfRef: PDFPageRef? {
        guard let pdfDocumentID, let pdfPageIndex else { return nil }
        return PDFPageRef(documentID: pdfDocumentID, pageIndex: pdfPageIndex)
    }
}

/// Zugriff auf die PDF-Dateien; fehlende kommen aus der Cloud.
@MainActor
final class PDFFiles {
    static let shared = PDFFiles()

    var store: PDFFileStore?

    func localURL(for id: UUID) -> URL? {
        store?.localURL(for: id)
    }

    func url(for id: UUID) async -> URL? {
        guard let store else { return nil }
        if let local = store.localURL(for: id) { return local }
        _ = try? await store.fetch(id)
        return store.localURL(for: id)
    }
}

/// Fertig gerendertes Bild, das zwischen Hintergrund und Oberfläche wechselt.
/// Ein CGImage ändert sich nach dem Erzeugen nie.
struct RenderedPDFImage: @unchecked Sendable {
    let image: CGImage
}

/// Was der Import über eine PDF wissen muss.
struct PDFInspection: Sendable {
    let isLocked: Bool
    let pageSizes: [PDFImportPlan.PageSize]
}

/// PDF-Seiten zeichnen. Läuft auch im Hintergrund, deshalb ohne gemeinsamen Zustand:
/// Jeder Aufruf öffnet seine eigene Kopie des Dokuments.
enum PDFRendering {
    /// Längste Seite in Pixeln. Sehr scharf, belegt aber höchstens etwa 60 MB pro Seite.
    static let maxDimension: CGFloat = 3200

    /// Größe, wie man die Seite sieht: Zuschnitt und Drehung der PDF sind berücksichtigt.
    static func displaySize(of page: PDFPage) -> CGSize {
        let box = page.bounds(for: .cropBox)
        return abs(page.rotation) % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width)
    }

    static func inspect(_ url: URL) -> PDFInspection? {
        guard let document = PDFDocument(url: url) else { return nil }
        if document.isLocked { return PDFInspection(isLocked: true, pageSizes: []) }
        let sizes = (0..<document.pageCount).compactMap { index -> PDFImportPlan.PageSize? in
            guard let page = document.page(at: index) else { return nil }
            let size = displaySize(of: page)
            return PDFImportPlan.PageSize(width: Double(size.width), height: Double(size.height))
        }
        return PDFInspection(isLocked: false, pageSizes: sizes)
    }

    /// Als Bild rendern. `scale` = Pixel pro Punkt.
    static func renderImage(url: URL, pageIndex: Int, scale: CGFloat) -> RenderedPDFImage? {
        guard let page = PDFDocument(url: url)?.page(at: pageIndex) else { return nil }
        let size = displaySize(of: page)
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        guard width > 0, height > 0,
              let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: ctx)
        return ctx.makeImage().map(RenderedPDFImage.init(image:))
    }

    /// Als Vektoren in einen Zeichenkontext von UIKit (Ursprung oben links).
    static func draw(_ page: PDFPage, in ctx: CGContext, size: CGSize) {
        ctx.saveGState()
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        page.draw(with: .cropBox, to: ctx)
        ctx.restoreGState()
    }
}

/// Die PDF-Seite unter der Zeichenfläche. Sie wird als Bild gerendert und beim
/// Hineinzoomen schärfer nachgerendert; das Schreiben darüber bleibt so flüssig.
final class PDFPageBackgroundView: UIView {
    private let ref: PDFPageRef
    private let pageSize: CGSize
    private let status = UILabel()
    private var requestedScale: CGFloat = 0
    private var task: Task<Void, Never>?

    init(ref: PDFPageRef, pageSize: CGSize) {
        self.ref = ref
        self.pageSize = pageSize
        super.init(frame: CGRect(origin: .zero, size: pageSize))
        backgroundColor = .white
        isUserInteractionEnabled = false
        layer.contentsGravity = .resize
        status.text = "PDF wird geladen …"
        status.font = .preferredFont(forTextStyle: .footnote)
        status.textColor = .secondaryLabel
        status.textAlignment = .center
        status.frame = bounds
        status.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(status)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) wird nicht benutzt")
    }

    /// `pixelsPerPoint`: was der Bildschirm gerade braucht (Bildschirm × Zoom).
    func updateResolution(pixelsPerPoint: CGFloat) {
        let limit = PDFRendering.maxDimension / max(1, max(pageSize.width, pageSize.height))
        let target = min(pixelsPerPoint, limit)
        // Nur schärfer werden lohnt sich, und nur bei einem spürbaren Unterschied.
        guard target > requestedScale * 1.15 else { return }
        requestedScale = target
        task?.cancel()
        let ref = ref
        task = Task { [weak self] in
            guard let url = await PDFFiles.shared.url(for: ref.documentID) else {
                self?.status.text = "PDF ist gerade nicht erreichbar. Prüfe die Verbindung."
                self?.requestedScale = 0 // beim nächsten Mal neu versuchen
                return
            }
            let rendered = await Task.detached(priority: .userInitiated) {
                PDFRendering.renderImage(url: url, pageIndex: ref.pageIndex, scale: target)
            }.value
            guard !Task.isCancelled, let self else { return }
            guard let rendered else {
                self.status.text = "Diese PDF-Seite konnte nicht gelesen werden."
                return
            }
            self.layer.contents = rendered.image
            self.status.isHidden = true
        }
    }
}

/// Vorschau der ersten PDF-Seite in der Bibliothek.
struct PDFThumbnailView: View {
    let ref: PDFPageRef

    @State private var image: RenderedPDFImage?

    var body: some View {
        ZStack {
            Color.white
            if let image {
                Image(decorative: image.image, scale: 1)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "doc.richtext")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
            }
        }
        .aspectRatio(0.72, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            Text("PDF")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Esro.indigo, in: Capsule())
                .padding(6)
        }
        .shadow(color: .black.opacity(0.16), radius: 8, y: 4)
        .task(id: ref) {
            guard let url = await PDFFiles.shared.url(for: ref.documentID) else { return }
            let index = ref.pageIndex
            image = await Task.detached(priority: .utility) {
                PDFRendering.renderImage(url: url, pageIndex: index, scale: 0.6)
            }.value
        }
    }
}
