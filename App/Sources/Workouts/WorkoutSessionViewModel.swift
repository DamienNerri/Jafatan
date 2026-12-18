import Foundation
import JafatanCore

/// État du mode séance à la salle (JAF-31) : l'exercice en cours, ses séries à cocher avec les
/// répétitions et la charge réalisées (préremplies, modifiables), un minuteur de repos avec
/// notification locale, l'écran allumé entre `start()` et `stop()`.
///
/// Chaque série cochée est validée en code (`WorkoutSetInput`, mêmes bornes que la base), puis
/// enregistrée sur l'iPhone et envoyée par `WorkoutPlanViewModel` (gardée en file hors ligne).
@MainActor
final class WorkoutSessionViewModel: ObservableObject {
    static let completeLabel = "Série faite ✓"
    static let nextExerciseLabel = "Exercice suivant"
    static let finishEarlyLabel = "Terminer la séance"
    static let finishedTitle = "Séance terminée, bravo ! 🎉"
    static let finishedText = "Tes séries sont enregistrées. Hydrate-toi et savoure, tu l'as bien mérité."
    static let permissionExplanation = "Pour que le minuteur de repos sonne même téléphone verrouillé, autorise les notifications."
    static let deniedNotice = "Notifications désactivées : le repos s'affiche ici mais ne sonnera pas. Tu peux les activer dans Réglages."
    static let scheduleFailedNotice = "Impossible de programmer l'alerte de repos. Garde un œil sur le compte à rebours !"
    static let restDoneTitle = "Repos terminé ⏱️"
    static let restDoneText = "C'est reparti !"
    /// Identifiant de la notification de fin de repos (une seule à la fois).
    static let restNotificationId = "jafatan.workout.rest"
    /// Clé du minuteur de repos dans `CookingTimers` (un seul minuteur).
    private static let restTimerKey = 0

    let workout: StoredWorkout

    @Published private(set) var session: WorkoutSession
    /// Séries déjà faites de cette séance (affichage des cases cochées et préremplissage).
    @Published private(set) var doneSets: [DoneSet]
    /// Répétitions saisies pour la série affichée.
    @Published var repsText = ""
    /// Charge saisie pour la série affichée (vide = poids du corps).
    @Published var loadText = ""
    /// Erreur de saisie (répétitions ou charge absurdes) ; rien n'est enregistré.
    @Published private(set) var inputError: String?
    /// `true` une fois toutes les séries faites (écran de fin).
    @Published private(set) var isFinished = false
    /// Minuteur de repos (un au plus).
    @Published private(set) var timers = CookingTimers()
    @Published var showsPermissionExplanation = false
    /// Message à afficher (autorisation refusée, alerte non programmée) ; `nil` sinon.
    @Published var notice: String?
    /// Instant du dernier rafraîchissement (retour au premier plan) : force le recalcul de l'affichage.
    @Published private(set) var lastRefresh: Date
    /// `true` pendant l'enregistrement d'une série : un double appui est ignoré.
    @Published private(set) var isSaving = false

    private let planViewModel: WorkoutPlanViewModel
    private let screen: ScreenAwakeControlling
    private let notifications: TimerNotificationScheduling
    private let now: () -> Date
    /// Valeur de la veille avant `start()` ; `nil` hors du mode séance.
    private var previousIdleTimerDisabled: Bool?
    /// `true` si la notification du repos en cours attend la réponse à la demande d'autorisation.
    private var restAwaitingPermission = false

    init(
        workout: StoredWorkout,
        doneSets: [DoneSet],
        planViewModel: WorkoutPlanViewModel,
        screen: ScreenAwakeControlling,
        notifications: TimerNotificationScheduling,
        now: @escaping () -> Date = Date.init
    ) {
        self.workout = workout
        self.doneSets = doneSets
        self.planViewModel = planViewModel
        self.screen = screen
        self.notifications = notifications
        self.now = now
        self.lastRefresh = now()
        self.session = WorkoutSession(workout: workout, doneSets: doneSets)
        self.isFinished = session.isFinished
        prefill()
    }

    // MARK: - Écran toujours allumé

    /// Empêche la mise en veille et mémorise la valeur d'avant. Sans effet si déjà démarré.
    func start() {
        guard previousIdleTimerDisabled == nil else { return }
        previousIdleTimerDisabled = screen.isIdleTimerDisabled
        screen.isIdleTimerDisabled = true
    }

    /// Rétablit la veille d'avant `start()` et annule le minuteur de repos et sa notification.
    func stop() {
        cancelRest()
        guard let previous = previousIdleTimerDisabled else { return }
        screen.isIdleTimerDisabled = previous
        previousIdleTimerDisabled = nil
    }

    // MARK: - Exercice et série en cours

    var exercises: [StoredWorkoutExercise] { workout.exercises }

    var currentExercise: StoredWorkoutExercise? {
        exercises.indices.contains(session.exerciseIndex) ? exercises[session.exerciseIndex] : nil
    }

    var progressText: String { session.progressText }

    /// Numéro de la série affichée (à partir de 1), `nil` une fois la séance terminée.
    var currentSetNumber: Int? { session.setNumber }

    /// Détail prévu de l'exercice en cours (« 3 × 10 · 16 kg · repos 1 min 30 »).
    var currentDetail: String? {
        guard let exercise = currentExercise else { return nil }
        return WorkoutPlanViewModel.exerciseDetail(exercise)
    }

    /// `true` si la série `number` de l'exercice en cours est déjà faite.
    func isSetDone(_ number: Int) -> Bool {
        session.isDone(exerciseIndex: session.exerciseIndex, setNumber: number)
    }

    /// Série réalisée enregistrée pour l'exercice en cours, pour afficher « 10 × 16 kg ».
    func doneText(setNumber: Int) -> String? {
        guard let exercise = currentExercise,
              let set = doneSets.first(where: { $0.workoutExerciseId == exercise.id && $0.setNumber == setNumber })
        else { return nil }
        if let load = set.loadKg {
            return "\(set.repsDone) × \(NumberInput.format(load)) kg"
        }
        return "\(set.repsDone) rép."
    }

    var canGoToNextExercise: Bool { !session.isFinished && !session.isLastExercise }

    /// Coche la série affichée : valide la saisie (rien n'est enregistré si elle est absurde),
    /// l'enregistre (iPhone puis serveur), lance le repos, puis passe à la série suivante.
    /// Dernière série : la séance est marquée terminée.
    func completeSet() async {
        guard !isSaving, let exercise = currentExercise, let setNumber = session.setNumber else { return }
        let values: WorkoutSetInput.Values
        do {
            values = try WorkoutSetInput.validate(reps: repsText, load: loadText)
        } catch {
            inputError = (error as? LocalizedError)?.errorDescription ?? WorkoutPlanServiceError.unknown.message
            return
        }
        inputError = nil
        isSaving = true
        defer { isSaving = false }
        let set = DoneSet(workoutExerciseId: exercise.id, setNumber: setNumber,
                          repsDone: values.reps, loadKg: values.loadKg, doneAt: now())
        doneSets.removeAll { $0.isSameSet(as: set) }
        doneSets.append(set)
        session.completeSet()
        prefill()
        await planViewModel.record(set)

        if session.isFinished {
            await finish()
        } else {
            await startRest(seconds: exercise.restSeconds,
                            exerciseName: currentExercise?.exerciseName ?? exercise.exerciseName)
        }
    }

    /// Passe à l'exercice suivant sans faire les séries restantes (machine prise, douleur…).
    func nextExercise() {
        guard canGoToNextExercise else { return }
        cancelRest()
        session.nextExercise()
        inputError = nil
        prefill()
    }

    /// « Terminer la séance » sur le dernier exercice, sans faire les séries restantes.
    var canFinishEarly: Bool { !isFinished && !session.isFinished && session.isLastExercise }

    /// Termine la séance : marquée faite (iPhone puis serveur), écran et minuteur rétablis.
    /// Le formulaire de ressenti s'affiche ensuite.
    func finish() async {
        guard !isFinished else { return }
        stop()
        isFinished = true
        await planViewModel.markDone(workoutId: workout.id)
    }

    /// État du formulaire de ressenti de cette séance (JAF-32).
    func makeFeedbackViewModel() -> WorkoutFeedbackViewModel {
        WorkoutFeedbackViewModel(workout: workout, planViewModel: planViewModel)
    }

    func dismissInputError() {
        inputError = nil
    }

    /// Préremplit la série affichée : dernière série saisie de l'exercice, sinon les valeurs prévues.
    private func prefill() {
        guard let exercise = currentExercise, !session.isFinished else {
            repsText = ""
            loadText = ""
            return
        }
        let values = WorkoutSetInput.prefill(for: exercise, doneSets: doneSets)
        repsText = WorkoutSetInput.repsText(values.reps)
        loadText = WorkoutSetInput.loadText(values.loadKg)
    }

    // MARK: - Minuteur de repos

    var isResting: Bool { timers.isActive(step: Self.restTimerKey) }

    func isRestFinished(at date: Date) -> Bool { timers.isFinished(step: Self.restTimerKey, at: date) }

    func restRemaining(at date: Date) -> TimeInterval { timers.remaining(step: Self.restTimerKey, at: date) }

    /// « 1:25 », ou « C'est reparti ! » une fois le repos terminé.
    func restText(at date: Date) -> String {
        isRestFinished(at: date) ? Self.restDoneText : CookingTimers.formatted(restRemaining(at: date))
    }

    /// Lance le repos après une série et programme la notification de fin (si autorisée).
    /// Premier repos : explication d'abord, la demande système suit `confirmPermission()`.
    func startRest(seconds: Int, exerciseName: String) async {
        cancelRest()
        guard timers.start(step: Self.restTimerKey, seconds: seconds, now: now()) else { return }
        switch await notifications.authorizationStatus() {
        case .authorized:
            await scheduleRestNotification(exerciseName: exerciseName)
        case .denied:
            notice = Self.deniedNotice
        case .notDetermined:
            restAwaitingPermission = true
            showsPermissionExplanation = true
        }
    }

    /// Après l'explication : demande l'autorisation système, puis programme la notification en attente.
    func confirmPermission() async {
        showsPermissionExplanation = false
        let granted = await notifications.requestAuthorization()
        let waiting = restAwaitingPermission
        restAwaitingPermission = false
        guard granted else {
            notice = Self.deniedNotice
            return
        }
        if waiting {
            await scheduleRestNotification(exerciseName: currentExercise?.exerciseName ?? workout.title)
        }
    }

    /// L'utilisateur refuse l'explication : le repos s'affiche sans notification.
    func declinePermission() {
        showsPermissionExplanation = false
        restAwaitingPermission = false
        notice = Self.deniedNotice
    }

    /// « Passer le repos » : supprime le minuteur et sa notification.
    func skipRest() {
        cancelRest()
    }

    /// Retour au premier plan : le temps restant est recalculé depuis l'heure de fin.
    func refresh() {
        lastRefresh = now()
    }

    func dismissNotice() {
        notice = nil
    }

    private func cancelRest() {
        restAwaitingPermission = false
        guard timers.cancel(step: Self.restTimerKey) else { return }
        notifications.cancel(ids: [Self.restNotificationId])
    }

    private func scheduleRestNotification(exerciseName: String) async {
        guard isResting, !timers.isPaused(step: Self.restTimerKey) else { return }
        let remaining = restRemaining(at: now())
        guard remaining > 0 else { return }
        do {
            try await notifications.schedule(
                id: Self.restNotificationId,
                title: Self.restDoneTitle,
                body: "\(Self.restDoneText) Série suivante : \(exerciseName)",
                after: remaining
            )
        } catch {
            notice = Self.scheduleFailedNotice
            return
        }
        // Repos annulé pendant la programmation : on retire la notification.
        if !isResting {
            notifications.cancel(ids: [Self.restNotificationId])
        }
    }
}
