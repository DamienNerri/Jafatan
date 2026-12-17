import SwiftUI
import Charts
import JafatanCore

/// Écran « Progression » (JAF-18) : dernier poids, variation, courbe des pesées et moyenne mobile.
/// Nommé `WeightProgressView` pour ne pas masquer `SwiftUI.ProgressView`.
struct WeightProgressView: View {
    @ObservedObject var viewModel: ProgressViewModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if viewModel.isOffline {
                    StatusBanner(systemImage: "wifi.slash", text: ProgressViewModel.offlineMessage, color: .jafTextSecondary)
                }
                if let error = viewModel.errorMessage {
                    StatusBanner(systemImage: "exclamationmark.triangle", text: error, color: .jafAlert)
                        .onTapGesture { viewModel.dismissError() }
                }
                if viewModel.isEmpty {
                    emptyState
                } else {
                    summary
                    chartCard
                    historyCard
                }
            }
            .padding()
        }
        .background(Color.jafBackground.ignoresSafeArea())
        .navigationTitle("Progression")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    viewModel.startEntry()
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Ajouter une pesée")
            }
        }
        .sheet(isPresented: $viewModel.isShowingEntry) {
            WeighInSheet(viewModel: viewModel)
        }
        .task { await viewModel.load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await viewModel.syncPending() }
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 16) {
            if viewModel.isLoading {
                ProgressView()
                    .tint(Color.accentColor)
                    .frame(maxWidth: .infinity)
            } else {
                Image(systemName: "scalemass")
                    .font(.largeTitle)
                    .foregroundStyle(Color.accentColor)
                Text(ProgressViewModel.emptyMessage)
                    .font(.body)
                    .foregroundStyle(Color.jafTextPrimary)
                addButton
            }
        }
        .jafCardStyle()
    }

    private var addButton: some View {
        Button {
            viewModel.startEntry()
        } label: {
            Label("Ajouter une pesée", systemImage: "plus")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let latest = viewModel.latestText {
                Text(latest)
                    .font(.jafNumber(.largeTitle))
                    .foregroundStyle(Color.jafTextPrimary)
            }
            if let change = viewModel.changeText {
                Text(change)
                    .font(.subheadline)
                    .foregroundStyle(Color.jafTextSecondary)
            }
            if viewModel.pendingCount > 0 {
                Label("En attente d'envoi", systemImage: "icloud.and.arrow.up")
                    .font(.caption)
                    .foregroundStyle(Color.jafTextSecondary)
            }
            addButton
            if viewModel.isReviewAvailable {
                reviewButton
            }
        }
        .jafCardStyle()
        .sheet(isPresented: $viewModel.isShowingReview) {
            if let review = viewModel.review {
                WeeklyReviewSheet(summary: review) { viewModel.isShowingReview = false }
            }
        }
    }

    /// Bilan hebdomadaire (JAF-30) : actif si le dernier bilan date d'au moins 7 jours.
    private var reviewButton: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                Task { await viewModel.requestReview() }
            } label: {
                HStack {
                    if viewModel.isReviewing {
                        ProgressView()
                            .tint(Color.accentColor)
                    } else {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                    }
                    Text("Voir mon bilan")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(!viewModel.canReview)

            if let next = viewModel.nextReviewText {
                Text(next)
                    .font(.caption)
                    .foregroundStyle(Color.jafTextSecondary)
            }
            if let error = viewModel.reviewError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Color.jafAlert)
                    .onTapGesture { viewModel.dismissReviewError() }
            }
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Période", selection: $viewModel.period) {
                ForEach(WeightPeriod.allCases, id: \.self) { period in
                    Text(period.label).tag(period)
                }
            }
            .pickerStyle(.segmented)

            if viewModel.visibleWeighIns.isEmpty {
                Text("Aucune pesée sur cette période. Choisis « Tout » pour voir tout ton parcours.")
                    .font(.subheadline)
                    .foregroundStyle(Color.jafTextSecondary)
            } else {
                Chart {
                    ForEach(viewModel.visibleWeighIns) { weighIn in
                        PointMark(
                            x: .value("Jour", ProgressViewModel.chartDate(weighIn.day), unit: .day),
                            y: .value("Poids", weighIn.weightKg)
                        )
                        .foregroundStyle(Color.jafTextSecondary)
                    }
                    ForEach(viewModel.trendPoints, id: \.day) { point in
                        LineMark(
                            x: .value("Jour", ProgressViewModel.chartDate(point.day), unit: .day),
                            y: .value("Moyenne 7 jours", point.averageKg)
                        )
                        .foregroundStyle(Color.accentColor)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        .interpolationMethod(.monotone)
                    }
                }
                .chartYScale(domain: viewModel.chartRange)
                .frame(height: 220)
                .accessibilityLabel("Courbe de ton poids et moyenne sur 7 jours")

                HStack(spacing: 16) {
                    Label("Pesées", systemImage: "circle.fill")
                        .foregroundStyle(Color.jafTextSecondary)
                    Label("Moyenne sur 7 jours", systemImage: "line.diagonal")
                        .foregroundStyle(Color.accentColor)
                }
                .font(.caption)
            }
        }
        .jafCardStyle()
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mes pesées")
                .font(.headline)
                .foregroundStyle(Color.jafTextPrimary)
            ForEach(Array(viewModel.weighIns.reversed().prefix(10))) { weighIn in
                HStack {
                    Text(weighIn.day.frenchLabel)
                        .foregroundStyle(Color.jafTextSecondary)
                    Spacer()
                    Text(ProgressViewModel.kgText(weighIn.weightKg))
                        .font(.jafNumber(.body))
                        .foregroundStyle(Color.jafTextPrimary)
                }
                .font(.subheadline)
            }
        }
        .jafCardStyle()
    }
}

/// Feuille du bilan hebdomadaire : message (rédigé par l'IA ou texte de secours) et chiffres
/// calculés en code par le serveur.
private struct WeeklyReviewSheet: View {
    let summary: WeeklyReviewSummary
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(summary.message)
                        .font(.body)
                        .foregroundStyle(Color.jafTextPrimary)
                        .jafCardStyle()

                    if summary.decision != .insufficientData {
                        VStack(alignment: .leading, spacing: 12) {
                            if let change = ProgressViewModel.reviewChangeText(summary) {
                                row(systemImage: "scalemass", title: "Évolution", value: change)
                            }
                            row(systemImage: "slider.horizontal.3", title: "Ajustement", value: ProgressViewModel.reviewDeltaText(summary))
                            row(systemImage: "flame", title: "Tes calories", value: ProgressViewModel.reviewCaloriesText(summary))
                            Text("Ton prochain plan de repas utilisera ces calories.")
                                .font(.caption)
                                .foregroundStyle(Color.jafTextSecondary)
                        }
                        .jafCardStyle()
                    }
                }
                .padding()
            }
            .background(Color.jafBackground.ignoresSafeArea())
            .navigationTitle(ProgressViewModel.reviewTitle(summary))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer", action: onClose)
                        .bold()
                }
            }
        }
        .tint(Color.accentColor)
        .presentationDetents([.medium, .large])
    }

    private func row(systemImage: String, title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Label(title, systemImage: systemImage)
                .foregroundStyle(Color.jafTextSecondary)
            Spacer()
            Text(value)
                .font(.jafNumber(.body))
                .foregroundStyle(Color.jafTextPrimary)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}

/// Bandeau d'information (hors ligne, erreur).
private struct StatusBanner: View {
    let systemImage: String
    let text: String
    let color: Color

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.subheadline)
            .foregroundStyle(color)
            .jafCardStyle()
    }
}
