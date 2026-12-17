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
        }
        .jafCardStyle()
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
