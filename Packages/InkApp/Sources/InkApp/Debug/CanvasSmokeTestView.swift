import InkCore
import PencilKit
import SwiftUI

/// Smoke-Test: Zeichnen mit PencilKit, Zeichnung in Supabase Storage
/// hochladen und wieder laden, und prüfen, dass RLS fremde Pfade ablehnt.
///
/// Das ist NICHT der echte Canvas – nur der Beweis, dass die Kette
/// xtool → iPad → PencilKit → Login → Storage funktioniert.
struct CanvasSmokeTestView: View {
    let blobs: any BlobStore
    let userID: UUID

    @State private var drawing = PKDrawing()
    @State private var status = "Zeichne etwas und tippe auf „Hochladen“."
    @State private var isBusy = false

    /// Feste Test-Seite, damit „Laden“ nach einem Neustart dieselbe Datei findet.
    private let testPageID = UUID(uuidString: "00000000-0000-4000-8000-0000000000aa")!

    private var path: StoragePath { .drawing(ownerID: userID, pageID: testPageID) }

    var body: some View {
        NavigationStack {
            PencilCanvas(drawing: $drawing)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Canvas-Test")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button("Leeren", systemImage: "trash") { drawing = PKDrawing() }
                        Button("Laden", systemImage: "icloud.and.arrow.down") { run(load) }
                        Button("Hochladen", systemImage: "icloud.and.arrow.up") { run(upload) }
                        Button("RLS-Test", systemImage: "lock.shield") { run(rlsProbe) }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    Text(status)
                        .font(.footnote)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(.thinMaterial, in: Capsule())
                        .padding(.bottom, 12)
                }
                .disabled(isBusy)
        }
    }

    private func run(_ action: @escaping @MainActor () async -> Void) {
        isBusy = true
        Task {
            await action()
            isBusy = false
        }
    }

    private func upload() async {
        let data = drawing.dataRepresentation()
        do {
            try await blobs.put(data, at: path)
            status = "✅ Hochgeladen: \(drawing.strokes.count) Striche, \(data.count / 1024) KB → \(path)"
        } catch {
            status = "❌ Upload: \(error.localizedDescription)"
        }
    }

    private func load() async {
        do {
            guard let data = try await blobs.data(at: path) else {
                status = "Noch nichts hochgeladen."
                return
            }
            drawing = try PKDrawing(data: data)
            status = "✅ Geladen: \(drawing.strokes.count) Striche"
        } catch {
            status = "❌ Laden: \(error.localizedDescription)"
        }
    }

    /// Versucht, in den Ordner eines ANDEREN Benutzers zu schreiben.
    /// Erfolg wäre ein Sicherheitsproblem.
    private func rlsProbe() async {
        let foreign = StoragePath.drawing(ownerID: UUID(), pageID: testPageID)
        do {
            try await blobs.put(Data("x".utf8), at: foreign)
            status = "⚠️ Fremder Pfad wurde akzeptiert – Storage-Policies prüfen!"
        } catch {
            status = "✅ RLS ok: fremder Pfad abgelehnt"
        }
    }
}

/// PKCanvasView in SwiftUI. Wird später durch den echten Canvas ersetzt.
struct PencilCanvas: UIViewRepresentable {
    @Binding var drawing: PKDrawing

    func makeCoordinator() -> Coordinator { Coordinator(drawing: $drawing) }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawing = drawing
        canvas.delegate = context.coordinator
        canvas.backgroundColor = .white
        canvas.overrideUserInterfaceStyle = .light // weißes Papier, schwarze Tinte
        canvas.tool = PKInkingTool(.pen, color: .black, width: 3)
        #if targetEnvironment(macCatalyst)
        canvas.drawingPolicy = .anyInput // Maus/Trackpad am Mac
        #else
        canvas.drawingPolicy = .default  // folgt der Systemeinstellung „Nur Apple Pencil“
        #endif

        let picker = context.coordinator.toolPicker
        picker.addObserver(canvas)
        picker.setVisible(true, forFirstResponder: canvas)
        // Erst wenn die View im Fenster ist, darf sie First Responder werden.
        Task { @MainActor in canvas.becomeFirstResponder() }
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        if canvas.drawing != drawing {
            canvas.drawing = drawing
        }
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let toolPicker = PKToolPicker()
        private var drawing: Binding<PKDrawing>

        init(drawing: Binding<PKDrawing>) {
            self.drawing = drawing
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            drawing.wrappedValue = canvasView.drawing
        }
    }
}
