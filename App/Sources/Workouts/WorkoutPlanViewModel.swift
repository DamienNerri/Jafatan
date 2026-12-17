import Foundation
import JafatanCore

/// Un jour du programme prêt à afficher : séances, activités fixes, ou repos.
struct WorkoutDayModel: Identifiable, Equatable {
    let day: PlanDay
    let label: String
    let workouts: [StoredWorkout]

    var id: String { day.description }
    var isRest: Bool { workouts.isEmpty }
}

/// Ce que montre la carte « Séance du jour » de l'accueil.
enum TodayWorkout: Equatable {
    /// Pas de programme pour cette semaine.
    case noPlan
    /// Jour de repos.
    case rest
    /// Séances (ou activités fixes) du jour.
    case workouts([StoredWorkout])
}

/// État partagé par l'accueil (séance du jour) et l'écran du programme de la semaine (JAF-31).
///
/// Au chargement, le programme en cache de ce compte s'affiche tout de suite (mode hors ligne).
/// Les séries saisies en mode séance sont d'abord enregistrées sur l'iPhone (file d'envoi), puis
/// envoyées ; la file est toujours envoyée AVANT de relire le programme du serveur, pour ne jamais
/// écraser une saisie hors ligne.
@MainActor
final class WorkoutPlanViewModel: ObservableObject {
    static let offlineMessage = "Hors ligne : tu consultes ton programme enregistré, tes séries partiront dès le retour du réseau."
    static let cappedMessage = "On a gardé un jour de repos dans ta semaine : la récupération fait partie du progrès 💪"
    static let painNotice = "Une douleur qui persiste ? Parles-en à un professionnel de santé."
    static let restText = "Repos aujourd'hui : récupère bien, tes muscles se construisent maintenant 😌"
    static let noPlanText = "Ton programme de la semaine, calé sur ton niveau et ton matériel, en un tap."

    @Published private(set) var cached: CachedWorkoutPlan?
    @Published private(set) var isLoading = false
    @Published private(set) var isGenerating = false
    @Published private(set) var isSyncing = false
    @Published private(set) var isOffline = false
    @Published private(set) var errorMessage: String?
    /// Message d'information après une génération (jour de repos gardé), sinon `nil`.
    @Published private(set) var infoMessage: String?

    private let ownerId: UUID
    private let service: WorkoutPlanService?
    private let store: WorkoutPlanStore
    private let now: () -> Date
    private let timeZone: TimeZone
    /// Appelé quand il faut d'abord remplir les préférences sport.
    var onNeedSportPreferences: () -> Void

    init(
        ownerId: UUID,
        service: WorkoutPlanService?,
        store: WorkoutPlanStore,
        now: @escaping () -> Date = Date.init,
        timeZone: TimeZone = .current,
        onNeedSportPreferences: @escaping () -> Void = {}
    ) {
        self.ownerId = ownerId
        self.service = service
        self.store = store
        self.now = now
        self.timeZone = timeZone
        self.onNeedSportPreferences = onNeedSportPreferences
        self.cached = store.cached(for: ownerId)
    }

    var today: PlanDay { PlanDay(now(), in: timeZone) }

    /// Lundi de la semaine en cours.
    var weekStart: PlanDay { WorkoutWeek.weekStart(for: today) }

    /// Le programme de la semaine en cours (un programme plus ancien en cache n'est pas affiché).
    var plan: StoredWorkoutPlan? {
        guard let plan = cached?.plan, plan.weekStart == weekStart else { return nil }
        return plan
    }

    /// Nombre de saisies (séries et séances terminées) qui attendent d'être envoyées.
    var pendingCount: Int { (cached?.pendingSets.count ?? 0) + (cached?.pendingDone.count ?? 0) }

    // MARK: - Chargement et génération

    /// Affiche le cache, envoie la file en attente, puis relit le programme de la semaine.
    /// Sans réseau, le cache reste affiché avec un bandeau discret.
    func load() async {
        if cached == nil { cached = store.cached(for: ownerId) }
        guard let service else { return }
        isLoading = true
        defer { isLoading = false }
        // Hors ligne : on garde le cache et sa file intacts.
        guard await syncPending() else { return }
        do {
            let remote = try await service.plan(weekStart: weekStart)
            isOffline = false
            if let remote {
                show(remote)
            } else if let current = cached, !current.hasPending, current.plan.weekStart != weekStart {
                // Programme d'une semaine passée, tout envoyé : on peut l'oublier.
                cached = nil
                try? store.delete()
            }
            errorMessage = nil
        } catch {
            let serviceError = error as? WorkoutPlanServiceError ?? .unknown
            isOffline = serviceError == .network
            if plan == nil { errorMessage = serviceError.message }
        }
    }

    /// « Générer mon programme » pour la semaine en cours. Sans préférences sport, le serveur répond
    /// 422 et on ouvre leur écran. Un programme déjà existant (409) est simplement relu.
    func generate() async {
        guard !isGenerating else { return }
        guard let service else {
            errorMessage = WorkoutPlanServiceError.network.message
            return
        }
        isGenerating = true
        errorMessage = nil
        infoMessage = nil
        defer { isGenerating = false }
        do {
            let capped = try await service.generate(weekStart: weekStart)
            if capped { infoMessage = Self.cappedMessage }
            try await reloadPlan(service)
        } catch WorkoutPlanServiceError.planExists {
            // Déjà généré (autre appareil, double appui) : on affiche celui du serveur.
            do {
                try await reloadPlan(service)
            } catch {
                errorMessage = (error as? WorkoutPlanServiceError ?? .unknown).message
            }
        } catch WorkoutPlanServiceError.sportPreferencesMissing {
            errorMessage = WorkoutPlanServiceError.sportPreferencesMissing.message
            onNeedSportPreferences()
        } catch {
            let serviceError = error as? WorkoutPlanServiceError ?? .unknown
            isOffline = serviceError == .network && plan != nil
            errorMessage = serviceError.message
        }
    }

    private func reloadPlan(_ service: WorkoutPlanService) async throws {
        if let remote = try await service.plan(weekStart: weekStart) {
            show(remote)
        }
        isOffline = false
    }

    // MARK: - Saisies du mode séance

    /// Enregistre une série sur l'iPhone (visible tout de suite, gardée hors ligne), puis l'envoie.
    func record(_ set: DoneSet) async {
        guard let current = cached else { return }
        persist(current.recording(set, at: now()))
        await syncPending()
    }

    /// Marque la séance terminée sur l'iPhone, puis l'envoie.
    func markDone(workoutId: Int) async {
        guard let current = cached else { return }
        persist(current.markingDone(workoutId: workoutId, at: now()))
        await syncPending()
    }

    /// Envoie la file en attente (après une saisie, au chargement, au retour au premier plan).
    /// Recommence tant que de nouvelles saisies arrivent pendant l'envoi. Ce qui a été envoyé est
    /// retiré de la file ; le reste attend la prochaine tentative.
    /// - Returns: `false` si le serveur n'a pas pu être joint (réseau), `true` sinon.
    @discardableResult
    func syncPending() async -> Bool {
        guard let service else { return false }
        guard !isSyncing else { return true }
        isSyncing = true
        defer { isSyncing = false }
        while let pending = cached, pending.hasPending {
            let sets = pending.pendingSets
            let done = pending.pendingDone
            do {
                if !sets.isEmpty {
                    try await service.saveSets(sets)
                }
                for workoutId in done {
                    try await service.markDone(workoutId: workoutId)
                }
            } catch {
                let serviceError = error as? WorkoutPlanServiceError ?? .unknown
                isOffline = serviceError == .network
                if !isOffline { errorMessage = serviceError.message }
                return !isOffline
            }
            isOffline = false
            if let latest = cached {
                persist(latest.removingSent(sets: sets, done: done, at: now()))
            }
        }
        return true
    }

    func dismissError() {
        errorMessage = nil
    }

    func dismissInfo() {
        infoMessage = nil
    }

    private func show(_ remote: StoredWorkoutPlan) {
        let base = cached ?? CachedWorkoutPlan(ownerId: ownerId, plan: remote, savedAt: now())
        persist(base.replacingPlan(with: remote, at: now()))
    }

    private func persist(_ updated: CachedWorkoutPlan) {
        cached = updated
        try? store.save(updated)
    }

    // MARK: - Affichage

    /// Les 7 jours de la semaine du programme.
    var dayModels: [WorkoutDayModel] {
        guard let plan else { return [] }
        return plan.days.map { day in
            WorkoutDayModel(
                day: day,
                label: day == today ? "Aujourd'hui · \(day.frenchLabel)" : day.frenchLabel,
                workouts: plan.workouts(on: day)
            )
        }
    }

    /// Carte « Séance du jour » de l'accueil.
    var todayWorkout: TodayWorkout {
        guard let plan else { return .noPlan }
        let workouts = plan.workouts(on: today)
        return workouts.isEmpty ? .rest : .workouts(workouts)
    }

    /// « Renforcement · 45 min · 5 exercices », ou « Activité fixe · 60 min ».
    nonisolated static func summary(_ workout: StoredWorkout) -> String {
        var parts = [workout.isFixedActivity ? WorkoutKind.fixedActivity.label : workout.kind.label,
                     "\(workout.durationMinutes) min"]
        let count = workout.exercises.count
        if count > 0 {
            parts.append("\(count) exercice\(count > 1 ? "s" : "")")
        }
        return parts.joined(separator: " · ")
    }

    /// « 3 × 10 · 16 kg · repos 1 min 30 », ou « 2 × 12 · poids du corps · repos 1 min ».
    nonisolated static func exerciseDetail(_ exercise: StoredWorkoutExercise) -> String {
        var parts = ["\(exercise.sets) × \(exercise.reps)"]
        if let load = exercise.plannedLoadKg {
            parts.append("\(NumberInput.format(load)) kg")
        } else {
            parts.append("poids du corps")
        }
        if exercise.restSeconds > 0 {
            parts.append("repos \(restLabel(exercise.restSeconds))")
        }
        return parts.joined(separator: " · ")
    }

    /// « 45 s », « 1 min », « 1 min 30 ».
    nonisolated static func restLabel(_ seconds: Int) -> String {
        let total = max(0, seconds)
        if total < 60 { return "\(total) s" }
        let minutes = total / 60
        let rest = total % 60
        return rest == 0 ? "\(minutes) min" : "\(minutes) min \(rest < 10 ? "0" : "")\(rest)"
    }

    /// Statut affiché d'une séance (« Faite ✓ »), sinon `nil`.
    nonisolated static func statusText(_ workout: StoredWorkout) -> String? {
        switch workout.status {
        case .done: return "Faite ✓"
        case .skipped: return "Passée"
        case .planned: return nil
        }
    }

    /// État du mode séance pour cette séance, ou `nil` si elle ne s'y prête pas (activité fixe,
    /// séance sans exercice, programme absent).
    func sessionViewModel(
        for workout: StoredWorkout,
        screen: ScreenAwakeControlling,
        notifications: TimerNotificationScheduling
    ) -> WorkoutSessionViewModel? {
        guard let plan, workout.canStartSession, let current = plan.workout(id: workout.id) else { return nil }
        return WorkoutSessionViewModel(
            workout: current,
            doneSets: plan.doneSets(for: current),
            planViewModel: self,
            screen: screen,
            notifications: notifications,
            now: now
        )
    }
}
