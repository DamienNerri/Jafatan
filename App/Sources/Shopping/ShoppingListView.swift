import SwiftUI
import JafatanCore

/// Liste de courses (JAF-27) : date des courses et jours couverts, génération depuis le plan de repas,
/// articles par rayon à cocher au magasin, ajout manuel. Utilisable hors ligne.
struct ShoppingListView: View {
    @ObservedObject var viewModel: ShoppingListViewModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Ta liste de courses")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Color.jafTextPrimary)

                if viewModel.isOffline {
                    Label(ShoppingListViewModel.offlineMessage, systemImage: "wifi.slash")
                        .font(.caption)
                        .foregroundStyle(Color.jafTextSecondary)
                }
                if let error = viewModel.errorMessage {
                    ErrorLabel(message: error)
                }

                PeriodCard(viewModel: viewModel)

                if let list = viewModel.list {
                    ListHeader(viewModel: viewModel)
                    AddItemRow(viewModel: viewModel)
                    if list.lines.isEmpty {
                        Text(ShoppingListViewModel.emptyListMessage)
                            .font(.subheadline)
                            .foregroundStyle(Color.jafTextSecondary)
                    }
                    ForEach(viewModel.sections, id: \.aisle) { section in
                        VStack(alignment: .leading, spacing: 8) {
                            SectionTitle(section.aisle.label)
                            VStack(spacing: 0) {
                                ForEach(section.lines) { line in
                                    LineRow(line: line) {
                                        Task { await viewModel.toggle(line.id) }
                                    }
                                    if line.id != section.lines.last?.id {
                                        Divider()
                                    }
                                }
                            }
                            .jafCardStyle()
                        }
                    }
                } else {
                    Text("Choisis le jour de tes courses et le nombre de jours de repas : on calcule tout pour toi !")
                        .font(.subheadline)
                        .foregroundStyle(Color.jafTextSecondary)
                }
            }
            .padding()
        }
        .background(Color.jafBackground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await viewModel.syncPending() }
            }
        }
        .confirmationDialog(
            "Remplacer ta liste actuelle ?",
            isPresented: $viewModel.isConfirmingRegenerate,
            titleVisibility: .visible
        ) {
            Button("Générer une nouvelle liste", role: .destructive) {
                Task { await viewModel.generate() }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Les cases cochées et les articles ajoutés à la main seront remis à zéro.")
        }
    }
}

/// Choix de la date des courses et du nombre de jours, puis génération.
private struct PeriodCard: View {
    @ObservedObject var viewModel: ShoppingListViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(selection: $viewModel.shoppingDate) {
                ForEach(viewModel.dateChoices, id: \.self) { day in
                    Text(ShoppingListViewModel.dateText(day, today: viewModel.today)).tag(day)
                }
            } label: {
                Label("Date des courses", systemImage: "cart")
                    .foregroundStyle(Color.jafTextPrimary)
            }
            .pickerStyle(.menu)

            Picker(selection: $viewModel.days) {
                ForEach(viewModel.dayChoices, id: \.self) { days in
                    Text(ShoppingListViewModel.dayCountText(days))
                        .tag(days)
                        .disabled(!viewModel.isDayChoiceEnabled(days))
                }
            } label: {
                Label("Repas couverts", systemImage: "calendar")
                    .foregroundStyle(Color.jafTextPrimary)
            }
            .pickerStyle(.menu)

            if let note = viewModel.planCoverageNote {
                Label(note, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(Color.jafTextSecondary)
            }

            Button {
                Task { await viewModel.requestGenerate() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "list.bullet.clipboard")
                    Text(viewModel.list == nil ? "Générer ma liste" : "Générer une nouvelle liste")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!viewModel.canGenerate)
        }
        .jafCardStyle()
    }
}

/// Période de la liste affichée et progression.
private struct ListHeader: View {
    @ObservedObject var viewModel: ShoppingListViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let period = viewModel.listPeriodText {
                Text(period)
                    .font(.headline)
                    .foregroundStyle(Color.jafTextPrimary)
            }
            if let progress = viewModel.progressText {
                Text(progress)
                    .font(.subheadline)
                    .foregroundStyle(Color.jafTextSecondary)
            }
        }
    }
}

/// Champ d'ajout d'un article à la main.
private struct AddItemRow: View {
    @ObservedObject var viewModel: ShoppingListViewModel

    var body: some View {
        HStack(spacing: 8) {
            TextField("Ajouter un article (ex. éponges)", text: $viewModel.newItemName)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.done)
                .onSubmit { Task { await viewModel.addManualItem() } }
            Button {
                Task { await viewModel.addManualItem() }
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
            }
            .accessibilityLabel("Ajouter l'article")
        }
    }
}

/// Une ligne à cocher : nom, quantité calculée en code.
private struct LineRow: View {
    let line: ShoppingLine
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: line.checked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(line.checked ? Color.jafSuccess : Color.jafTextSecondary)
                Text(line.name)
                    .strikethrough(line.checked)
                    .foregroundStyle(line.checked ? Color.jafTextSecondary : Color.jafTextPrimary)
                    .multilineTextAlignment(.leading)
                Spacer()
                if let quantity = ShoppingListViewModel.quantityText(line) {
                    Text(quantity)
                        .font(.subheadline)
                        .foregroundStyle(Color.jafTextSecondary)
                }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(line.checked ? .isSelected : [])
    }
}
