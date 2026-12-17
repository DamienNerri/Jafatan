import SwiftUI
import JafatanCore

/// Mode cuisine plein écran : une étape à la fois en très grand (Dynamic Type), glissement entre les
/// étapes ou gros boutons, ingrédients de l'étape rappelés. L'écran reste allumé tant que la vue est
/// affichée ; la veille est rétablie à la fermeture.
struct CookingModeView: View {
    @StateObject private var viewModel: CookingModeViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showsAllIngredients = false

    init(viewModel: CookingModeViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 16) {
            header

            if viewModel.isEmpty {
                emptyContent
            } else {
                TabView(selection: Binding(
                    get: { viewModel.currentIndex },
                    set: { viewModel.go(to: $0) }
                )) {
                    ForEach(Array(viewModel.steps.enumerated()), id: \.element.id) { index, step in
                        stepPage(index: index, step: step)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.easeInOut, value: viewModel.currentIndex)
            }

            controls
        }
        .padding()
        .background(Color.jafBackground.ignoresSafeArea())
        .onAppear { viewModel.start() }
        .onDisappear { viewModel.stop() }
        .onChange(of: viewModel.isFinished) { _, finished in
            if finished { dismiss() }
        }
        .sheet(isPresented: $showsAllIngredients) {
            allIngredientsSheet
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.progressText.uppercased())
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)
                Text(viewModel.title)
                    .font(.subheadline)
                    .foregroundStyle(Color.jafTextSecondary)
                    .lineLimit(2)
            }
            Spacer()
            Button {
                viewModel.stop()
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.largeTitle)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.jafTextSecondary)
            }
            .accessibilityLabel("Quitter le mode cuisine")
        }
    }

    private func stepPage(index: Int, step: StepLine) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(step.text)
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(Color.jafTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                let lines = viewModel.stepIngredients(at: index)
                if lines.isEmpty {
                    allIngredientsButton
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle("Pour cette étape")
                        ForEach(lines) { line in
                            ingredientRow(line)
                        }
                        allIngredientsButton
                    }
                    .jafCardStyle()
                }
            }
            .padding(.vertical)
        }
    }

    private var emptyContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(CookingModeViewModel.emptyText)
                    .font(.title.weight(.semibold))
                    .foregroundStyle(Color.jafTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle("Ingrédients")
                    ForEach(viewModel.ingredients) { line in
                        ingredientRow(line)
                    }
                }
                .jafCardStyle()
            }
            .padding(.vertical)
        }
        .frame(maxHeight: .infinity)
    }

    private var allIngredientsButton: some View {
        Button("Voir tous les ingrédients") {
            showsAllIngredients = true
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(Color.accentColor)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            if !viewModel.isEmpty {
                Button {
                    viewModel.previous()
                } label: {
                    Label(CookingModeViewModel.previousLabel, systemImage: "chevron.left")
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.bordered)
                .tint(Color.accentColor)
                .disabled(!viewModel.canGoBack)
            }

            Button {
                viewModel.primaryAction()
            } label: {
                Text(viewModel.primaryLabel)
                    .font(.title3.weight(.bold))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.accentColor)
        }
    }

    private func ingredientRow(_ line: IngredientLine) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(line.quantityText)
                .font(.jafNumber(.title3))
                .foregroundStyle(Color.accentColor)
                .frame(minWidth: 90, alignment: .leading)
            Text(line.name)
                .font(.title3)
                .foregroundStyle(Color.jafTextPrimary)
        }
    }

    private var allIngredientsSheet: some View {
        NavigationStack {
            List(viewModel.ingredients) { line in
                ingredientRow(line)
                    .listRowBackground(Color.jafCard)
            }
            .scrollContentBackground(.hidden)
            .background(Color.jafBackground)
            .navigationTitle("Ingrédients")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer") { showsAllIngredients = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
