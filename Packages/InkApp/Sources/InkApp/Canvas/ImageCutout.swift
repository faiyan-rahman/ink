import CoreImage
import InkCore
import PhotosUI
import SwiftUI
import UIKit
import Vision

extension Notification.Name {
    /// Ein Bild ist aus der Cloud angekommen: Seiten neu zeichnen.
    static let pageImageArrived = Notification.Name("esro.pageImageArrived")
}

/// Bilder für die Darstellung: aus dem Speicher, von der Platte oder aus der Cloud.
@MainActor
final class PageImages {
    static let shared = PageImages()

    var store: ImageAssetStore?
    private let cache = NSCache<NSUUID, UIImage>()
    private var requested: Set<UUID> = []

    /// `nil` = noch nicht da; es wird im Hintergrund geholt und danach neu gezeichnet.
    func image(_ id: UUID) -> UIImage? {
        if let cached = cache.object(forKey: id as NSUUID) { return cached }
        guard let store else { return nil }
        if let url = store.localURL(for: id), let image = UIImage(contentsOfFile: url.path) {
            cache.setObject(image, forKey: id as NSUUID)
            return image
        }
        if requested.insert(id).inserted {
            Task {
                if (try? await store.fetch(id)) == true {
                    requested.remove(id)
                    NotificationCenter.default.post(name: .pageImageArrived, object: nil)
                }
            }
        }
        return nil
    }

    /// Was beim letzten Versuch nicht geklappt hat, darf erneut versucht werden.
    func retryMissing() {
        guard !requested.isEmpty else { return }
        requested = []
        NotificationCenter.default.post(name: .pageImageArrived, object: nil)
    }
}

/// Bilder vorbereiten und ausschneiden. Läuft im Hintergrund, deshalb nur mit `Data`.
enum ImageCutout {
    enum CutoutError: Error {
        case notAnImage, noSubject
    }

    private static func upright(_ data: Data, maxDimension: CGFloat = 1800) -> UIImage? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(1, maxDimension / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// Foto für die Seite: als JPEG und in handlicher Größe.
    static func preparedPhoto(_ data: Data) -> (data: Data, aspect: Double)? {
        guard let image = upright(data), let jpeg = image.jpegData(compressionQuality: 0.85) else { return nil }
        return (jpeg, Double(image.size.height / image.size.width))
    }

    /// Ausgangsbild für einen Sticker: PNG, damit Durchsichtiges erhalten bleibt.
    static func preparedSticker(_ data: Data) -> Data? {
        upright(data)?.pngData()
    }

    /// Hintergrund automatisch entfernen, direkt auf dem iPad.
    static func removingBackground(from data: Data) throws -> Data {
        guard let cgImage = UIImage(data: data)?.cgImage else { throw CutoutError.notAnImage }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])
        guard let result = request.results?.first else { throw CutoutError.noSubject }
        let buffer = try result.generateMaskedImage(
            ofInstances: result.allInstances,
            from: handler,
            croppedToInstancesExtent: true)
        let output = CIImage(cvPixelBuffer: buffer)
        guard let cut = CIContext().createCGImage(output, from: output.extent),
              let png = UIImage(cgImage: cut).pngData()
        else { throw CutoutError.notAnImage }
        return png
    }

    /// Von Hand ausschneiden. `polygon` in Bildpunkten.
    static func cut(_ data: Data, polygon: [CGPoint]) -> Data? {
        guard polygon.count >= 3, let image = UIImage(data: data) else { return nil }
        let path = CGMutablePath()
        path.addLines(between: polygon)
        path.closeSubpath()
        let box = path.boundingBox.intersection(CGRect(origin: .zero, size: image.size))
        guard box.width >= 2, box.height >= 2 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let result = UIGraphicsImageRenderer(size: box.size, format: format).image { context in
            let ctx = context.cgContext
            ctx.translateBy(x: -box.minX, y: -box.minY)
            ctx.addPath(path)
            ctx.clip()
            image.draw(at: .zero)
        }
        return result.pngData()
    }
}

/// Wofür gerade ein Foto ausgewählt wird.
enum PhotoPurpose {
    case page, sticker
}

struct CutoutSource: Identifiable {
    let id = UUID()
    let data: Data
}

/// Eigenen Sticker gestalten: automatisch freistellen oder von Hand ausschneiden.
struct StickerCutoutSheet: View {
    let source: CutoutSource
    let onSave: (Data) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var current: Data?
    /// Einmal entpackt, damit das Zeichnen nicht bei jedem Punkt neu dekodiert.
    @State private var shown: UIImage?
    @State private var isWorking = false
    @State private var isDrawing = false
    @State private var message: String?
    @State private var line: [CGPoint] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                GeometryReader { proxy in
                    preview(in: proxy.size)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 10) {
                    Button("Automatisch freistellen", systemImage: "wand.and.stars") {
                        Task { await removeBackground() }
                    }
                    Button(isDrawing ? "Zeichnen beenden" : "Selbst ausschneiden", systemImage: "scissors") {
                        isDrawing.toggle()
                        line = []
                        message = isDrawing ? "Fahre mit Pencil oder Finger um das, was bleiben soll." : nil
                    }
                    Button("Zurücksetzen", systemImage: "arrow.uturn.backward") {
                        current = source.data
                        isDrawing = false
                        line = []
                        message = nil
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isWorking)
            }
            .padding(20)
            .navigationTitle("Eigener Sticker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        if let current { onSave(current) }
                        dismiss()
                    }
                    .disabled(current == nil || isWorking)
                }
            }
        }
        .onChange(of: current) { _, data in
            shown = data.flatMap { UIImage(data: $0) }
        }
        .task {
            current = source.data
            await removeBackground()
        }
    }

    @ViewBuilder
    private func preview(in size: CGSize) -> some View {
        ZStack {
            CheckerboardBackground()
            if let image = shown {
                let box = fittedRect(image.size, in: size)
                Image(uiImage: image)
                    .resizable()
                    .frame(width: box.width, height: box.height)
                    .position(x: box.midX, y: box.midY)
                if isDrawing {
                    Path { $0.addLines(line) }
                        .stroke(Esro.indigo, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round, dash: [7, 5]))
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { line.append($0.location) }
                                .onEnded { _ in finishDrawing(image: image, box: box) })
                }
            }
            if isWorking {
                ProgressView("Wird freigestellt …")
                    .padding(16)
                    .esroGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private func fittedRect(_ image: CGSize, in size: CGSize) -> CGRect {
        let scale = min(size.width / max(1, image.width), size.height / max(1, image.height))
        let width = image.width * scale, height = image.height * scale
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    private func finishDrawing(image: UIImage, box: CGRect) {
        defer { line = [] }
        guard let current, box.width > 0 else { return }
        let scale = image.size.width / box.width
        let polygon = line.map { CGPoint(x: ($0.x - box.minX) * scale, y: ($0.y - box.minY) * scale) }
        guard let result = ImageCutout.cut(current, polygon: polygon) else {
            message = "Das war zu klein. Fahre einmal ganz um das Motiv."
            return
        }
        self.current = result
        isDrawing = false
        message = nil
    }

    private func removeBackground() async {
        guard let input = current else { return }
        isWorking = true
        defer { isWorking = false }
        let outcome = await Task.detached(priority: .userInitiated) {
            try? ImageCutout.removingBackground(from: input)
        }.value
        if let outcome {
            current = outcome
            message = nil
        } else {
            message = "Hier wurde kein klares Motiv gefunden. Schneide es selbst aus."
        }
    }
}

/// Zeigt, was durchsichtig ist.
struct CheckerboardBackground: View {
    var body: some View {
        Canvas { ctx, size in
            let cell: CGFloat = 14
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            for row in 0...Int(size.height / cell) {
                for column in 0...Int(size.width / cell) where (row + column) % 2 == 0 {
                    let rect = CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                    ctx.fill(Path(rect), with: .color(Color(white: 0.9)))
                }
            }
        }
    }
}
