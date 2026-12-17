import SwiftUI
import JafatanCore

/// Mode cuisine plein écran : une étape à la fois en très grand (Dynamic Type), glissement entre les
/// étapes ou gros boutons, ingrédients de l'étape rappelés. L'écran reste allumé tant que la vue est
/// affichée ; la veille est rétablie à la fermeture. Minuteurs par étape : compte à rebours visible,
/// pause, reprise, annulation, notification locale à la fin.
struct CookingModeView: View {
    @StateObject private var viewModel: CookingModeViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsAllIngredients = false

    init(viewModel: CookingModeViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 16) {
            header

            if !viewModel.otherActiveTimers.isEmpty {
                otherTimersBanner
            }

            if let notice = viewModel.notice {
                noticeBanner(notice)
            }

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
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { viewModel.refresh() }
        }
        .sheet(isPresented: $showsAllIngredients) {
            allIngredientsSheet
        }
        .alert("Active les notifications", isPresented: $viewModel.showsPermissionExplanation) {
            Button("Continuer") {
                Task { await viewModel.confirmPermission() }
            }
            Button("Pas maintenant", role: .cancel) {
                viewModel.declinePermission()
            }
        } message: {
            Text(CookingModeViewModel.permissionExplanation)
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

                timerSection(step: index)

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

    // MARK: - Minuteurs

    @ViewBuilder
    private func timerSection(step: Int) -> some View {
        if viewModel.isTimerActive(step: step) {
            VStack(spacing: 12) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let finished = viewModel.isTimerFinished(step: step, at: context.date)
                    Text(viewModel.remainingText(step: step, at: context.date))
                        .font(.jafNumber(.largeTitle))
                        .monospacedDigit()
                        .foregroundStyle(finished ? Color.jafSuccess : Color.accentColor)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Temps restant : \(viewModel.remainingText(step: step, at: context.date))")
                }
                .id(viewModel.lastRefresh)

                HStack(spacing: 12) {
                    if viewModel.isTimerPaused(step: step) {
                        Button {
                            Task { await viewModel.resumeTimer(step: step) }
                        } label: {
                            Label("Reprendre", systemImage: "play.fill")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityLabel("Reprendre le minuteur")
                    } else {
                        Button {
                            viewModel.pauseTimer(step: step)
                        } label: {
                            Label("Pause", systemImage: "pause.fill")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Mettre le minuteur en pause")
                    }
                    Button {
                        viewModel.cancelTimer(step: step)
                    } label: {
                        Label("Annuler", systemImage: "xmark")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Annuler le minuteur")
                }
                .font(.title3.weight(.semibold))
                .tint(Color.accentColor)
            }
            .jafCardStyle()
        } else if let label = viewModel.startTimerLabel(at: step) {
            Button {
                Task { await viewModel.startTimer(step: step) }
            } label: {
                Label(label, systemImage: "timer")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.bordered)
            .tint(Color.accentColor)
        }
    }

    /// Minuteurs qui tournent sur d'autres étapes : un appui y ramène.
    private var otherTimersBanner: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(viewModel.otherActiveTimers, id: \.self) { step in
                        Button {
                            viewModel.go(to: step)
                        } label: {
                            Label(
                                "Étape \(step + 1) · \(viewModel.remainingText(step: step, at: context.date))",
                                systemImage: viewModel.isTimerPaused(step: step) ? "pause.fill" : "timer"
                            )
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .tint(Color.accentColor)
                    }
                }
            }
        }
        .id(viewModel.lastRefresh)
    }

    private func noticeBanner(_ notice: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "bell.slash")
                .foregroundStyle(Color.accentColor)
            Text(notice)
                .font(.subheadline)
                .foregroundStyle(Color.jafTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                viewModel.dismissNotice()
            } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(Color.jafTextSecondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Fermer le message")
        }
        .jafCardStyle()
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
