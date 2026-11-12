import AuthenticationServices
import InkSync
import SwiftUI

struct LoginView: View {
    let auth: AuthService
    let appleSignInEnabled: Bool

    private enum Mode: String, CaseIterable, Identifiable {
        case signIn = "Anmelden"
        case signUp = "Registrieren"
        var id: Self { self }
    }

    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var isWorking = false
    @Environment(\.colorScheme) private var colorScheme

    private var canSubmit: Bool {
        email.contains("@") && password.count >= 8 && !isWorking
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Modus", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }

                Section {
                    TextField("E-Mail", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Passwort (mind. 8 Zeichen)", text: $password)
                        .textContentType(mode == .signIn ? .password : .newPassword)
                        .onSubmit(submit)
                }

                Section {
                    Button(action: submit) {
                        HStack {
                            Spacer()
                            if isWorking { ProgressView() } else { Text(mode.rawValue).bold() }
                            Spacer()
                        }
                    }
                    .disabled(!canSubmit)
                }

                if appleSignInEnabled {
                    Section {
                        SignInWithAppleButton(.signIn) { request in
                            auth.prepareAppleRequest(request)
                        } onCompletion: { result in
                            Task { await auth.handleAppleCompletion(result) }
                        }
                        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                        .frame(height: 48)
                        .listRowInsets(EdgeInsets())
                    }
                }

                if case .awaitingEmailConfirmation(let address) = auth.state {
                    Section {
                        Label("Bestätigungs-Mail an \(address) geschickt. Link öffnen, dann hier anmelden.",
                              systemImage: "envelope.badge")
                    }
                }

                if let error = auth.lastError {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Willkommen")
            .frame(maxWidth: 520) // auf dem iPad nicht über die ganze Breite
        }
    }

    private func submit() {
        guard canSubmit else { return }
        isWorking = true
        Task {
            switch mode {
            case .signIn: await auth.signIn(email: email, password: password)
            case .signUp: await auth.signUp(email: email, password: password)
            }
            isWorking = false
        }
    }
}
