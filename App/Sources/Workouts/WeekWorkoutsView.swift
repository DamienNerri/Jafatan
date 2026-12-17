import SwiftUI
import JafatanCore

/// Programme de la semaine (JAF-31) : 7 jours, séances, activités fixes et repos, et bouton
/// « Générer mon programme ».
struct WeekWorkoutsView: View {
    @ObservedObject var viewModel: WorkoutPlanViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Ton programme de la semaine")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Color.jafTextPrimary)

                WorkoutStatusBanner(viewModel: viewModel)

                if viewModel.plan != nil {
                    ForEach(viewModel.dayModels) { day in
                        WorkoutDayCard(day: day, viewModel: viewModel)
                    }
                    PainNotice()
                } else if viewModel.isLoading {
                    ProgressView()
                        .tint(Color.accentColor)
                        .frame(maxWidth: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Pas encore de programme cette semaine : lance-toi, ton coach t'attend !")
                            .font(.subheadline)
                            .foregroundStyle(Color.jafTextSecondary)
                        GenerateWorkoutPlanButton(viewModel: viewModel)
                    }
                    .jafCardStyle()
                }
            }
            .padding()
        }
        .background(Color.jafBackground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await viewModel.load() }
    }
}

/// Bandeau hors ligne, saisies en attente, message d'information et erreur.
struct WorkoutStatusBanner: View {
    @ObservedObject var viewModel: WorkoutPlanViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if viewModel.isOffline && viewModel.plan != nil {
                Label(WorkoutPlanViewModel.offlineMessage, systemImage: "wifi.slash")
                    .font(.caption)
                    .foregroundStyle(Color.jafTextSecondary)
            }
            if viewModel.pendingCount > 0 && !viewModel.isSyncing {
                Label("\(viewModel.pendingCount) saisie\(viewModel.pendingCount > 1 ? "s" : "") en attente d'envoi",
                      systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(Color.jafTextSecondary)
            }
            if let error = viewModel.errorMessage {
                ErrorLabel(message: error)
            }
            if let info = viewModel.infoMessage {
                HStack(alignment: .top) {
                    Label(info, systemImage: "bed.double.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color.jafSuccess)
                    Spacer()
                    Button {
                        viewModel.dismissInfo()
                    } label: {
                        Image(systemName: "xmark")
                            .foregroundStyle(Color.jafTextSecondary)
                    }
                    .accessibilityLabel("Fermer")
                }
            }
        }
    }
}

/// Bouton « Générer mon programme » avec son état de chargement.
struct GenerateWorkoutPlanButton: View {
    @ObservedObject var viewModel: WorkoutPlanViewModel

    var body: some View {
        Button {
            Task { await viewModel.generate() }
        } label: {
            HStack(spacing: 8) {
                if viewModel.isGenerating {
                    ProgressView()
                    Text("Ton coach prépare ta semaine…")
                } else {
                    Image(systemName: "sparkles")
                    Text("Générer mon programme")
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(viewModel.isGenerating)
    }
}

/// Rappel statique de prudence, affiché sous le programme.
struct PainNotice: View {
    var body: some View {
        Label(WorkoutPlanViewModel.painNotice, systemImage: "cross.case")
            .font(.footnote)
            .foregroundStyle(Color.jafTextSecondary)
    }
}

/// Carte d'un jour : ses séances et activités fixes, ou « Repos ».
struct WorkoutDayCard: View {
    let day: WorkoutDayModel
    @ObservedObject var viewModel: WorkoutPlanViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(day.label)
                .font(.headline)
                .foregroundStyle(Color.jafTextPrimary)
            if day.isRest {
                Label("Repos", systemImage: "moon.zzz.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color.jafTextSecondary)
            } else {
                ForEach(day.workouts) { workout in
                    WorkoutRowView(workout: workout, viewModel: viewModel, showsExercises: true)
                    if workout.id != day.workouts.last?.id {
                        Divider()
                    }
                }
            }
        }
        .jafCardStyle()
    }
}

/// Une séance : type, durée, exercices prévus, et bouton du mode séance.
struct WorkoutRowView: View {
    let workout: StoredWorkout
    @ObservedObject var viewModel: WorkoutPlanViewModel
    let showsExercises: Bool
    @State private var activeWorkout: StoredWorkout? = nil

    init(workout: StoredWorkout, viewModel: WorkoutPlanViewModel, showsExercises: Bool) {
        self.workout = workout
        self.viewModel = viewModel
        self.showsExercises = showsExercises
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: workout.isFixedActivity ? "figure.pool.swim" : "dumbbell.fill")
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(workout.title)
                        .font(.headline)
                        .foregroundStyle(Color.jafTextPrimary)
                    Text(WorkoutPlanViewModel.summary(workout))
                        .font(.subheadline)
                        .foregroundStyle(Color.jafTextSecondary)
                }
                Spacer()
                if let status = WorkoutPlanViewModel.statusText(workout) {
                    Text(status)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.jafSuccess)
                }
            }
            if showsExercises && !workout.exercises.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(workout.exercises) { exercise in
                        HStack(alignment: .firstTextBaseline) {
                            Text(exercise.exerciseName)
                                .font(.subheadline)
                                .foregroundStyle(Color.jafTextPrimary)
                            Spacer()
                            Text(WorkoutPlanViewModel.exerciseDetail(exercise))
                                .font(.caption)
                                .foregroundStyle(Color.jafTextSecondary)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }
            }
            if workout.canStartSession {
                Button {
                    activeWorkout = workout
                } label: {
                    Label(workout.status == .done ? "Revoir la séance" : "Démarrer la séance",
                          systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.accentColor)
            }
        }
        .fullScreenCover(item: $activeWorkout) { selected in
            if let session = viewModel.sessionViewModel(
                for: selected,
                screen: UIApplicationScreenAwake(),
                notifications: UserNotificationTimerScheduler()
            ) {
                WorkoutSessionView(viewModel: session)
            }
        }
    }
}

/// Carte « Séance du jour » de l'accueil, à côté des repas.
struct TodayWorkoutCard: View {
    @ObservedObject var viewModel: WorkoutPlanViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WorkoutStatusBanner(viewModel: viewModel)
            switch viewModel.todayWorkout {
            case .noPlan:
                if viewModel.isLoading {
                    ProgressView()
                        .tint(Color.accentColor)
                        .frame(maxWidth: .infinity)
                } else {
                    Text(WorkoutPlanViewModel.noPlanText)
                        .font(.subheadline)
                        .foregroundStyle(Color.jafTextSecondary)
                    GenerateWorkoutPlanButton(viewModel: viewModel)
                }
            case .rest:
                Label(WorkoutPlanViewModel.restText, systemImage: "moon.zzz.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color.jafTextSecondary)
            case .workouts(let workouts):
                ForEach(workouts) { workout in
                    WorkoutRowView(workout: workout, viewModel: viewModel, showsExercises: false)
                }
            }
        }
        .jafCardStyle()
    }
}
