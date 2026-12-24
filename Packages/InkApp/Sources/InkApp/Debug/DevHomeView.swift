import InkCore
import InkSync
import SwiftUI
import UIKit

/// Platzhalter-Startseite für den Smoke-Test. Wird später durch die
/// Bibliothek (Ordner/Notizbücher) ersetzt.
struct DevHomeView: View {
    let session: AppSession
    let userID: UUID
    let email: String?

    var body: some View {
        TabView {
            CanvasSmokeTestView(blobs: session.blobs, userID: userID)
                .tabItem { Label("Canvas-Test", systemImage: "pencil.tip.crop.circle") }

            SyncTestView(backend: session.backend, userID: userID)
                .tabItem { Label("Sync-Test", systemImage: "arrow.triangle.2.circlepath") }

            AccountView(auth: session.auth, userID: userID, email: email)
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
        }
    }
}

struct AccountView: View {
    let auth: AuthService
    let userID: UUID
    let email: String?

    var body: some View {
        NavigationStack {
            List {
                LabeledContent("E-Mail", value: email ?? "–")
                LabeledContent("User-ID") {
                    Text(userID.lowercasedString)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
                #if targetEnvironment(macCatalyst)
                LabeledContent("Plattform", value: "Mac Catalyst")
                #else
                LabeledContent("Plattform", value: UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")
                #endif
                Button("Abmelden", role: .destructive) {
                    Task { await auth.signOut() }
                }
            }
            .navigationTitle("Account")
        }
    }
}
