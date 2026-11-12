import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Supabase

/// Login-Zustand der App. Views beobachten `state` und rufen die Methoden auf;
/// sie importieren dafür kein Supabase.
///
/// `@MainActor`, weil SwiftUI den Zustand auf dem Main-Thread liest.
/// `@Observable` (iOS 17), damit Views automatisch neu zeichnen.
@MainActor
@Observable
public final class AuthService {

    public enum State: Equatable {
        case loading
        case signedOut
        case signedIn(userID: UUID, email: String?)
        /// Registrierung ok, aber E-Mail muss noch bestätigt werden.
        case awaitingEmailConfirmation(email: String)
    }

    public private(set) var state: State = .loading
    public var lastError: String?

    private let backend: Backend
    private var listener: Task<Void, Never>?
    private var currentNonce: String?

    public init(backend: Backend) {
        self.backend = backend
    }

    /// Einmal beim App-Start aufrufen (z. B. in `.task {}`). Hört dauerhaft
    /// auf Login/Logout – auch Token-Refresh im Hintergrund.
    public func start() {
        guard listener == nil else { return }
        listener = Task { [weak self, backend] in
            for await (event, session) in backend.client.auth.authStateChanges {
                guard let self else { return }
                switch event {
                case .initialSession, .signedIn, .tokenRefreshed, .userUpdated:
                    // Offline-first: Auch eine abgelaufene gespeicherte Session
                    // zählt als eingeloggt – lokal arbeiten geht immer, der
                    // Token-Refresh passiert, sobald wieder Netz da ist.
                    if let session {
                        self.state = .signedIn(userID: session.user.id, email: session.user.email)
                    } else if event == .initialSession {
                        self.state = .signedOut
                    }
                case .signedOut:
                    self.state = .signedOut
                default:
                    break
                }
            }
        }
    }

    // MARK: E-Mail + Passwort

    public func signIn(email: String, password: String) async {
        await run {
            _ = try await self.backend.client.auth.signIn(email: email, password: password)
        }
    }

    public func signUp(email: String, password: String) async {
        await run {
            let response = try await self.backend.client.auth.signUp(email: email, password: password)
            if case .user = response {
                // Bestätigungsmail verschickt, noch keine Session.
                self.state = .awaitingEmailConfirmation(email: email)
            }
        }
    }

    public func signOut() async {
        await run { try await self.backend.client.auth.signOut() }
    }

    // MARK: Sign in with Apple
    //
    // Ablauf: Wir erzeugen eine Zufalls-"nonce", schicken ihren SHA-256-Hash an
    // Apple, Apple steckt ihn ins ID-Token, und Supabase prüft, dass unsere
    // Original-nonce dazu passt. So kann niemand ein abgefangenes Token
    // wiederverwenden.
    //
    // Braucht: Entitlement com.apple.developer.applesignin (nur mit bezahltem
    // Developer-Account) und den Apple-Provider im Supabase-Dashboard.

    /// Für `SignInWithAppleButton(onRequest:)`.
    public func prepareAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonce()
        currentNonce = nonce
        request.requestedScopes = [.fullName, .email]
        request.nonce = Self.sha256(nonce)
    }

    /// Für `SignInWithAppleButton(onCompletion:)`.
    public func handleAppleCompletion(_ result: Result<ASAuthorization, any Error>) async {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                lastError = error.localizedDescription
            }
        case .success(let authorization):
            guard
                let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                let tokenData = credential.identityToken,
                let idToken = String(data: tokenData, encoding: .utf8),
                let nonce = currentNonce
            else {
                lastError = "Apple hat kein gültiges Token geliefert."
                return
            }
            // Apple liefert den Namen NUR beim allerersten Login – jetzt merken.
            let fullName = credential.fullName
                .map { PersonNameComponentsFormatter.localizedString(from: $0, style: .default) }
                .flatMap { $0.isEmpty ? nil : $0 }
            await run {
                let session = try await self.backend.client.auth.signInWithIdToken(
                    credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce)
                )
                if let fullName {
                    try await self.backend.client
                        .from("profiles")
                        .update(["display_name": fullName])
                        .eq("id", value: session.user.id.uuidString.lowercased())
                        .execute()
                }
            }
        }
    }

    // MARK: Hilfen

    private func run(_ operation: @escaping @MainActor () async throws -> Void) async {
        lastError = nil
        do {
            try await operation()
        } catch {
            lastError = error.localizedDescription
        }
    }

    static func randomNonce(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in charset.randomElement(using: &generator)! })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
