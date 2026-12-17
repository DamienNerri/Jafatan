import SwiftUI
import UIKit
import JafatanCore

/// Écran « Groupe » (JAF-29) : mes groupes, créer, rejoindre avec un code, accès au partage.
struct GroupsView: View {
    @ObservedObject var viewModel: GroupsViewModel

    var body: some View {
        List {
            if viewModel.isUnavailable {
                Section {
                    Text("Les groupes ont besoin du serveur Jafatan, qui n'est pas configuré sur cette version.")
                        .foregroundStyle(Color.jafTextSecondary)
                }
            }

            if let message = viewModel.errorMessage {
                Section {
                    Text(message)
                        .foregroundStyle(viewModel.isOffline ? Color.jafTextSecondary : Color.jafAlert)
                }
            }

            Section("Tes groupes") {
                if viewModel.isLoading {
                    ProgressView()
                        .tint(Color.accentColor)
                        .frame(maxWidth: .infinity)
                } else if viewModel.isEmpty {
                    Text(GroupsViewModel.emptyMessage)
                        .foregroundStyle(Color.jafTextSecondary)
                } else {
                    ForEach(viewModel.groups) { group in
                        NavigationLink {
                            GroupDetailView(viewModel: viewModel, groupId: group.id)
                        } label: {
                            Label(group.name, systemImage: "person.3.fill")
                                .foregroundStyle(Color.jafTextPrimary)
                        }
                    }
                }
            }

            Section {
                Button { viewModel.startCreate() } label: {
                    Label("Créer un groupe", systemImage: "plus.circle.fill")
                }
                Button { viewModel.startJoin() } label: {
                    Label("Rejoindre avec un code", systemImage: "ticket.fill")
                }
            }
            .disabled(viewModel.isUnavailable)

            Section {
                NavigationLink {
                    SharingSettingsView(viewModel: viewModel)
                } label: {
                    Label("Ce que je partage", systemImage: "hand.raised.fill")
                        .foregroundStyle(Color.jafTextPrimary)
                }
            } footer: {
                Text("Par défaut, tu ne partages rien. Ton e-mail n'est jamais visible : tes amis voient seulement ton pseudo.")
                    .foregroundStyle(Color.jafTextSecondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.jafBackground.ignoresSafeArea())
        .navigationTitle("Groupe")
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .sheet(isPresented: $viewModel.isShowingCreate) {
            GroupFormSheet(viewModel: viewModel, mode: .create)
        }
        .sheet(isPresented: $viewModel.isShowingJoin) {
            GroupFormSheet(viewModel: viewModel, mode: .join)
        }
    }
}

/// Formulaire « Créer un groupe » ou « Rejoindre avec un code », avec le pseudo.
private struct GroupFormSheet: View {
    enum Mode { case create, join }

    @ObservedObject var viewModel: GroupsViewModel
    let mode: Mode
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    switch mode {
                    case .create:
                        TextField("Nom du groupe", text: $viewModel.newGroupName)
                    case .join:
                        TextField("Code (8 caractères)", text: $viewModel.joinCode)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.system(.body, design: .monospaced))
                    }
                }
                Section {
                    TextField("Ton pseudo", text: $viewModel.displayName)
                        .autocorrectionDisabled()
                } footer: {
                    Text("C'est le seul nom que tes amis verront. Ton e-mail reste privé.")
                        .foregroundStyle(Color.jafTextSecondary)
                }
                if let error = viewModel.formError {
                    Section {
                        Text(error)
                            .foregroundStyle(Color.jafAlert)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.jafBackground.ignoresSafeArea())
            .navigationTitle(mode == .create ? "Créer un groupe" : "Rejoindre un groupe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isSubmitting {
                        ProgressView()
                    } else {
                        Button(mode == .create ? "Créer" : "Rejoindre") {
                            Task {
                                switch mode {
                                case .create: await viewModel.createGroup()
                                case .join: await viewModel.joinGroup()
                                }
                            }
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Détail d'un groupe : pseudos des membres et ce qu'ils partagent, code d'invitation, quitter.
struct GroupDetailView: View {
    @ObservedObject var viewModel: GroupsViewModel
    let groupId: Int64
    @State private var isConfirmingLeave = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let error = viewModel.detailError {
                Section {
                    Text(error)
                        .foregroundStyle(Color.jafAlert)
                }
            }

            Section("Membres") {
                ForEach(viewModel.members(of: groupId)) { member in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(viewModel.isMe(member) ? "\(member.displayName) (toi)" : member.displayName)
                            .font(.headline)
                            .foregroundStyle(Color.jafTextPrimary)
                        Text(member.sharingSummary)
                            .font(.subheadline)
                            .foregroundStyle(Color.jafTextSecondary)
                    }
                }
            }

            Section {
                if let code = viewModel.inviteCodes[groupId] {
                    Text(code)
                        .font(.system(.title, design: .monospaced).bold())
                        .foregroundStyle(Color.accentColor)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity)
                    Button {
                        UIPasteboard.general.string = code
                    } label: {
                        Label("Copier le code", systemImage: "doc.on.doc")
                    }
                    ShareLink(item: GroupsViewModel.inviteMessage(
                        code: code,
                        groupName: viewModel.group(groupId)?.name ?? "Jafatan"
                    )) {
                        Label("Envoyer le code", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Button {
                        Task { await viewModel.makeInvite(groupId: groupId) }
                    } label: {
                        Label("Inviter un ami", systemImage: "person.badge.plus")
                    }
                }
            } header: {
                Text("Inviter")
            } footer: {
                Text("Le code marche 5 fois pendant 7 jours.")
                    .foregroundStyle(Color.jafTextSecondary)
            }

            Section {
                Button(role: .destructive) { isConfirmingLeave = true } label: {
                    Label("Quitter le groupe", systemImage: "rectangle.portrait.and.arrow.right")
                        .foregroundStyle(Color.jafAlert)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.jafBackground.ignoresSafeArea())
        .navigationTitle(viewModel.group(groupId)?.name ?? "Groupe")
        .task { await viewModel.loadMembers(groupId: groupId) }
        .refreshable { await viewModel.loadMembers(groupId: groupId) }
        .confirmationDialog("Quitter ce groupe ?", isPresented: $isConfirmingLeave, titleVisibility: .visible) {
            Button("Quitter", role: .destructive) {
                Task {
                    if await viewModel.leave(groupId: groupId) { dismiss() }
                }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Tes amis ne verront plus ce que tu partages. Tu pourras revenir avec un nouveau code.")
        }
    }
}
