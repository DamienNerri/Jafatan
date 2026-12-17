import SwiftUI
import JafatanCore

/// Saisie d'une pesée : poids (virgule acceptée) et jour (aujourd'hui par défaut, pas de jour futur).
/// Une seule pesée par jour : en ressaisir une remplace celle du même jour.
struct WeighInSheet: View {
    @ObservedObject var viewModel: ProgressViewModel
    @FocusState private var isWeightFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Ton poids", text: $viewModel.weightText)
                            .keyboardType(.decimalPad)
                            .focused($isWeightFocused)
                            .font(.jafNumber(.title2))
                        Text("kg")
                            .foregroundStyle(Color.jafTextSecondary)
                    }
                    DatePicker(
                        "Jour",
                        selection: $viewModel.entryDate,
                        in: ...viewModel.maxEntryDate,
                        displayedComponents: .date
                    )
                    .environment(\.locale, Locale(identifier: "fr_FR"))
                } footer: {
                    Text("Une pesée par jour : si tu en as déjà une ce jour-là, elle est remplacée.")
                }
                if let error = viewModel.entryError {
                    Section {
                        Text(error)
                            .foregroundStyle(Color.jafAlert)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.jafBackground.ignoresSafeArea())
            .navigationTitle("Nouvelle pesée")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { viewModel.isShowingEntry = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        Task { await viewModel.saveEntry() }
                    }
                    .bold()
                }
            }
            .onAppear { isWeightFocused = true }
        }
        .tint(Color.accentColor)
        .presentationDetents([.medium])
    }
}
