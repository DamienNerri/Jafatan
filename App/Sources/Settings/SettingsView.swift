import SwiftUI

/// Écran Réglages : compte, préférences, déconnexion, suppression du compte et version de l'app.
struct SettingsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let onEditProfile: () -> Void
    let onEditFood: () -> Void
    let onEditSport: () -> Void

    var body: some View {
        List {
            Section("Ton compte") {
                LabeledContent("E-mail", value: viewModel.emailText)
                    .foregroundStyle(Color.jafTextPrimary)
            }

            Section("Ton profil") {
                SettingsRow(title: "Modifier mon profil", systemImage: "person.crop.circle", action: onEditProfile)
                SettingsRow(title: "Mes préférences alimentaires", systemImage: "fork.knife", action: onEditFood)
                SettingsRow(title: "Ton sport", systemImage: "figure.run", action: onEditSport)
            }

            Section {
                Button {
                    Task { await viewModel.signOut() }
                } label: {
                    Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right")
                        .foregroundStyle(Color.jafTextPrimary)
                }
                .disabled(viewModel.isSigningOut || viewModel.isDeleting)
            }

            Section {
                Button(role: .destructive) { viewModel.requestDeletion() } label: {
                    HStack {
                        Label("Supprimer mon compte", systemImage: "trash")
                            .foregroundStyle(Color.jafAlert)
                        if viewModel.isDeleting {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(viewModel.isDeleting)
            } footer: {
                Text("Ton compte et toutes tes données seront effacés pour de bon.")
                    .foregroundStyle(Color.jafTextSecondary)
            }

            Section {
                Text(viewModel.versionText)
                    .font(.footnote)
                    .foregroundStyle(Color.jafTextSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.jafBackground.ignoresSafeArea())
        .navigationTitle("Réglages")
        .task { await viewModel.load() }
        .alert("Supprimer ton compte ?", isPresented: warningBinding) {
            Button("Annuler", role: .cancel) { viewModel.cancelDeletion() }
            Button("Continuer", role: .destructive) { viewModel.confirmWarning() }
        } message: {
            Text("Tes données seront effacées pour de bon : profil, préférences et pesées. Impossible de revenir en arrière.")
        }
        .sheet(isPresented: typingBinding) {
            DeleteConfirmationSheet(viewModel: viewModel)
                .interactiveDismissDisabled(viewModel.isDeleting)
        }
    }

    private var warningBinding: Binding<Bool> {
        Binding(
            get: { viewModel.deletionStep == .warning },
            set: { if !$0 && viewModel.deletionStep == .warning { viewModel.cancelDeletion() } }
        )
    }

    private var typingBinding: Binding<Bool> {
        Binding(
            get: { viewModel.deletionStep == .typing },
            set: { if !$0 && viewModel.deletionStep == .typing { viewModel.cancelDeletion() } }
        )
    }
}

/// Ligne cliquable des Réglages.
private struct SettingsRow: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Label {
                    Text(title).foregroundStyle(Color.jafTextPrimary)
                } icon: {
                    Image(systemName: systemImage).foregroundStyle(Color.accentColor)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote)
                    .foregroundStyle(Color.jafTextSecondary)
            }
        }
    }
}

/// 2ᵉ confirmation : taper le mot « SUPPRIMER » pour lancer la suppression.
private struct DeleteConfirmationSheet: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Dernière étape")
                .font(.largeTitle.bold())
                .foregroundStyle(Color.jafTextPrimary)
            Text("Pour confirmer, tape « \(SettingsViewModel.confirmationWord) ». Ton compte et toutes tes données seront effacés pour de bon.")
                .foregroundStyle(Color.jafTextSecondary)
            TextField(SettingsViewModel.confirmationWord, text: $viewModel.confirmationText)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .padding()
                .background(Color.jafCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .disabled(viewModel.isDeleting)
            if let error = viewModel.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color.jafAlert)
            }
            Spacer()
            Button(role: .destructive) {
                Task { await viewModel.confirmDeletion() }
            } label: {
                HStack {
                    if viewModel.isDeleting { ProgressView() }
                    Text("Supprimer définitivement")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.jafAlert)
            .controlSize(.large)
            .disabled(!viewModel.canConfirmDeletion)
            Button("Annuler") { viewModel.cancelDeletion() }
                .frame(maxWidth: .infinity)
                .foregroundStyle(Color.jafTextSecondary)
                .disabled(viewModel.isDeleting)
        }
        .padding()
        .background(Color.jafBackground.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }
}
