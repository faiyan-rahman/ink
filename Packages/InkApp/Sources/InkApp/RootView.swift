import InkCore
import InkSync
import SwiftUI

/// Was sich zwischen den Hüllen unterscheiden darf.
public struct RootOptions: Sendable {
    /// Sign in with Apple braucht ein Entitlement, das es nur mit bezahltem
    /// Developer-Account gibt. Spätere Xcode-Hülle: true, xtool-Hülle erstmal false.
    public var appleSignInEnabled: Bool

    public init(appleSignInEnabled: Bool = false) {
        self.appleSignInEnabled = appleSignInEnabled
    }
}

/// Einstiegspunkt für beide Hüllen: `WindowGroup { RootView() }`.
public struct RootView: View {
    private let options: RootOptions
    @State private var session: AppSession?
    @State private var configError: String?

    public init(options: RootOptions = RootOptions()) {
        self.options = options
    }

    public var body: some View {
        Group {
            if let session {
                SignedInSwitch(session: session, options: options)
            } else if let configError {
                ContentUnavailableView(
                    "Backend nicht konfiguriert",
                    systemImage: "gearshape.2",
                    description: Text(configError)
                )
            } else {
                ProgressView()
            }
        }
        // Schon hier, denn beim Kaltstart gibt es die Bibliothek noch nicht.
        .onOpenURL { url in
            if PauseRequest.isPauseURL(url) { PauseRequest.shared.isPending = true }
        }
        .task {
            guard session == nil, configError == nil else { return }
            do {
                // Bundle.module = Ressourcen-Bundle dieses Packages (funktioniert
                // in Xcode UND xtool, anders als Bundle.main).
                let config = try BackendConfig.load(from: .module)
                session = AppSession(config: config)
            } catch {
                configError = error.localizedDescription
            }
        }
    }
}

/// Die langlebigen Objekte einer App-Sitzung.
@MainActor
@Observable
final class AppSession {
    let backend: Backend
    let auth: AuthService
    let blobs: any BlobStore

    init(config: BackendConfig) {
        backend = Backend(config: config)
        auth = AuthService(backend: backend)
        blobs = SupabaseBlobStore(backend: backend)
    }
}

/// Zeigt je nach Login-Zustand Login oder App.
private struct SignedInSwitch: View {
    let session: AppSession
    let options: RootOptions

    var body: some View {
        Group {
            switch session.auth.state {
            case .loading:
                ProgressView("Anmeldung wird geprüft …")
            case .signedOut, .awaitingEmailConfirmation:
                LoginView(auth: session.auth, appleSignInEnabled: options.appleSignInEnabled)
            case .signedIn(let userID, let email):
                LibraryView(session: session, userID: userID, email: email)
            }
        }
        .task { session.auth.start() }
    }
}
