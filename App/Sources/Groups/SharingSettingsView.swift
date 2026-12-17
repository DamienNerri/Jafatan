import SwiftUI
import JafatanCore

/// Écran « Ce que je partage » (JAF-29, règles JAF-14) : deux interrupteurs, désactivés par défaut.
/// Chaque changement est envoyé tout de suite ; en cas d'échec l'interrupteur revient à l'état du serveur.
struct SharingSettingsView: View {
    @ObservedObject var viewModel: GroupsViewModel

    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(
                    get: { viewModel.sharing.shareWeightTrend },
                    set: { isOn in Task { await viewModel.setShareWeightTrend(isOn) } }
                )) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Tendance de mon poids")
                            .foregroundStyle(Color.jafTextPrimary)
                        Text("En baisse, stable ou en hausse sur 7 jours. Jamais ton poids exact.")
                            .font(.subheadline)
                            .foregroundStyle(Color.jafTextSecondary)
                    }
                }
                Toggle(isOn: Binding(
                    get: { viewModel.sharing.shareWorkoutCount },
                    set: { isOn in Task { await viewModel.setShareWorkoutCount(isOn) } }
                )) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Mes séances de la semaine")
                            .foregroundStyle(Color.jafTextPrimary)
                        Text("Seulement le nombre de séances réalisées.")
                            .font(.subheadline)
                            .foregroundStyle(Color.jafTextSecondary)
                    }
                }
            } footer: {
                Text("Ces réglages valent pour tous tes groupes. Tu peux tout couper à tout moment, c'est immédiat.")
                    .foregroundStyle(Color.jafTextSecondary)
            }
            .tint(Color.accentColor)
            .disabled(viewModel.isSavingSharing || viewModel.isUnavailable)

            if let error = viewModel.sharingError {
                Section {
                    Text(error)
                        .foregroundStyle(Color.jafAlert)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.jafBackground.ignoresSafeArea())
        .navigationTitle("Ce que je partage")
        .task { await viewModel.loadSharing() }
    }
}
