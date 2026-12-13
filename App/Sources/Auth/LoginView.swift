import SwiftUI

/// Écran de connexion : e-mail puis code à 6 chiffres. Pas de mot de passe, pas de lien magique.
struct LoginView: View {
    @StateObject private var viewModel: LoginViewModel
    @FocusState private var isFieldFocused: Bool

    init(auth: AuthService, onSignedIn: @escaping (AuthUser) -> Void) {
        _viewModel = StateObject(wrappedValue: LoginViewModel(auth: auth, onSignedIn: onSignedIn))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Jafatan")
                    .font(.system(.largeTitle, design: .rounded).bold())
                    .foregroundStyle(Color.accentColor)

                switch viewModel.step {
                case .email: emailStep
                case .code: codeStep
                }

                if let error = viewModel.errorMessage {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color.jafAlert)
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.jafBackground.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.2), value: viewModel.step)
        .onAppear { isFieldFocused = true }
    }

    // MARK: - Étapes

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Bienvenue ! 👋")
                .font(.title.bold())
                .foregroundStyle(Color.jafTextPrimary)
            Text("Entre ton e-mail : on t'envoie un code à 6 chiffres pour te connecter, sans mot de passe.")
                .foregroundStyle(Color.jafTextSecondary)
            TextField("ton@email.fr", text: $viewModel.email)
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.send)
                .focused($isFieldFocused)
                .onSubmit { Task { await viewModel.sendCode() } }
                .jafCardStyle()
            primaryButton("Recevoir mon code") { await viewModel.sendCode() }
        }
    }

    private var codeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Ton code")
                .font(.title.bold())
                .foregroundStyle(Color.jafTextPrimary)
            if let info = viewModel.infoMessage {
                Text(info)
                    .foregroundStyle(Color.jafTextSecondary)
            }
            TextField("123456", text: $viewModel.code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .font(.jafNumber(.title2))
                .focused($isFieldFocused)
                .jafCardStyle()
            primaryButton("Me connecter") { await viewModel.verifyCode() }
            HStack {
                Button("Renvoyer le code") { Task { await viewModel.resendCode() } }
                Spacer()
                Button("Changer d'e-mail") { viewModel.changeEmail() }
            }
            .font(.subheadline)
            .disabled(viewModel.isLoading)
        }
    }

    private func primaryButton(_ title: String, action: @escaping @MainActor () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Group {
                if viewModel.isLoading {
                    ProgressView()
                } else {
                    Text(title)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(viewModel.isLoading)
    }
}

/// Affiché quand `Config/Secrets.xcconfig` n'a pas été rempli (voir le README).
struct MissingConfigView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "gearshape.2")
                .font(.system(size: 48))
                .foregroundStyle(Color.accentColor)
            Text("Configuration Supabase manquante")
                .font(.title2.bold())
                .foregroundStyle(Color.jafTextPrimary)
                .multilineTextAlignment(.center)
            Text("Copie Config/Secrets.example.xcconfig en Config/Secrets.xcconfig, remplis l'URL et la clé anon du projet, puis relance l'app.")
                .foregroundStyle(Color.jafTextSecondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.jafBackground.ignoresSafeArea())
    }
}
