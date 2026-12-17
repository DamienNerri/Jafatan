import Foundation
import JafatanCore

/// État du mode cuisine : une étape à la fois, ingrédients de l'étape rappelés, écran toujours allumé
/// entre `start()` et `stop()`, minuteurs par étape avec notification locale à la fin (même appli en
/// arrière-plan ou écran verrouillé). Aucun réseau : tout vient de la recette déjà chargée.
@MainActor
final class CookingModeViewModel: ObservableObject {
    static let finishLabel = "Terminé, bon appétit !"
    static let nextLabel = "Suivant"
    static let previousLabel = "Précédent"
    static let emptyText = "Cette recette n'a pas d'étape. Laisse-toi guider par les ingrédients !"
    static let permissionExplanation = "Pour que le minuteur sonne même téléphone verrouillé, autorise les notifications."
    static let deniedNotice = "Notifications désactivées : le minuteur s'affiche ici mais ne sonnera pas. Tu peux les activer dans Réglages."
    static let scheduleFailedNotice = "Impossible de programmer l'alerte du minuteur. Garde un œil sur le compte à rebours !"
    static let timerDoneTitle = "Minuteur terminé ⏰"
    static let timerDoneText = "C'est prêt !"

    let title: String
    let steps: [StepLine]
    let ingredients: [IngredientLine]

    @Published private(set) var session: CookingSession
    /// `true` une fois la recette terminée (la vue se ferme).
    @Published private(set) var isFinished = false

    /// Minuteurs en cours (un par étape au plus, plusieurs en parallèle).
    @Published private(set) var timers = CookingTimers()
    /// `true` : la vue affiche l'explication avant la demande d'autorisation système.
    @Published var showsPermissionExplanation = false
    /// Message à afficher (autorisation refusée, alerte non programmée) ; `nil` sinon.
    @Published var notice: String?
    /// Instant du dernier rafraîchissement (retour au premier plan) : force le recalcul de l'affichage.
    @Published private(set) var lastRefresh: Date

    private let screen: ScreenAwakeControlling
    private let notifications: TimerNotificationScheduling
    private let now: () -> Date
    /// Étapes dont la notification attend la réponse à la demande d'autorisation.
    private var stepsAwaitingPermission: [Int] = []
    /// Valeur de la veille avant `start()` ; `nil` hors du mode cuisine.
    private var previousIdleTimerDisabled: Bool?
    /// Indices des ingrédients cités, étape par étape (calculés une fois).
    private let mentions: [[Int]]

    init(
        title: String,
        steps: [StepLine],
        ingredients: [IngredientLine],
        screen: ScreenAwakeControlling,
        notifications: TimerNotificationScheduling,
        now: @escaping () -> Date = { Date() }
    ) {
        self.title = title
        self.steps = steps
        self.ingredients = ingredients
        self.screen = screen
        self.notifications = notifications
        self.now = now
        self.lastRefresh = now()
        self.session = CookingSession(stepCount: steps.count)
        let names = ingredients.map(\.name)
        self.mentions = steps.map { StepIngredients.ingredientsMentioned(in: $0.text, ingredients: names) }
    }

    // MARK: - Écran toujours allumé

    /// Empêche la mise en veille et mémorise la valeur d'avant. Sans effet si déjà démarré.
    func start() {
        guard previousIdleTimerDisabled == nil else { return }
        previousIdleTimerDisabled = screen.isIdleTimerDisabled
        screen.isIdleTimerDisabled = true
    }

    /// Rétablit la valeur d'avant `start()` et annule tous les minuteurs et leurs notifications.
    /// Sans effet si le mode n'est pas démarré et qu'aucun minuteur ne tourne (double appel).
    func stop() {
        let stopped = timers.cancelAll()
        stepsAwaitingPermission = []
        if !stopped.isEmpty {
            notifications.cancel(ids: stopped.map { Self.notificationId(step: $0) })
        }
        guard let previous = previousIdleTimerDisabled else { return }
        screen.isIdleTimerDisabled = previous
        previousIdleTimerDisabled = nil
    }

    // MARK: - Navigation

    var currentIndex: Int { session.index }
    var isEmpty: Bool { session.isEmpty }
    var progressText: String { session.progressText }
    var canGoBack: Bool { !session.isFirst }
    var canGoForward: Bool { !session.isLast }

    var currentStepText: String {
        steps.indices.contains(session.index) ? steps[session.index].text : Self.emptyText
    }

    /// Libellé du bouton principal : « Suivant », ou « Terminé, bon appétit ! » sur la dernière étape.
    var primaryLabel: String { session.isLast ? Self.finishLabel : Self.nextLabel }

    /// Ingrédients cités dans l'étape affichée (vide : la vue propose « Voir tous les ingrédients »).
    var stepIngredients: [IngredientLine] { stepIngredients(at: session.index) }

    func stepIngredients(at index: Int) -> [IngredientLine] {
        guard mentions.indices.contains(index) else { return [] }
        return mentions[index].map { self.ingredients[$0] }
    }

    func next() { session.next() }

    func previous() { session.previous() }

    /// Glissement de page : va à l'étape `index` (ramenée dans les bornes).
    func go(to index: Int) { session.go(to: index) }

    /// Bouton principal : étape suivante, ou fin de la recette sur la dernière étape.
    func primaryAction() {
        if session.isLast {
            finish()
        } else {
            session.next()
        }
    }

    /// Termine la recette : rétablit la veille et demande la fermeture.
    func finish() {
        stop()
        isFinished = true
    }

    // MARK: - Minuteurs

    /// Identifiant de la notification du minuteur de l'étape `step` (index à partir de 0).
    static func notificationId(step: Int) -> String { "jafatan.cooking.\(step)" }

    /// Durée du minuteur proposé sur l'étape (`nil` : pas de bouton minuteur).
    func timerSeconds(at step: Int) -> Int? {
        guard steps.indices.contains(step), let seconds = steps[step].timerSeconds, seconds > 0 else { return nil }
        return seconds
    }

    /// Libellé du bouton de lancement : « Lancer le minuteur (10 min) ».
    func startTimerLabel(at step: Int) -> String? {
        timerSeconds(at: step).map { "Lancer le minuteur (\(CookingTimers.durationLabel(seconds: $0)))" }
    }

    func isTimerActive(step: Int) -> Bool { timers.isActive(step: step) }

    func isTimerPaused(step: Int) -> Bool { timers.isPaused(step: step) }

    func isTimerFinished(step: Int, at date: Date) -> Bool { timers.isFinished(step: step, at: date) }

    /// Temps restant, toujours recalculé depuis l'heure de fin (jamais négatif).
    func remaining(step: Int, at date: Date) -> TimeInterval { timers.remaining(step: step, at: date) }

    /// « 9:05 », ou « C'est prêt ! » une fois le minuteur terminé.
    func remainingText(step: Int, at date: Date) -> String {
        isTimerFinished(step: step, at: date) ? Self.timerDoneText : CookingTimers.formatted(remaining(step: step, at: date))
    }

    /// Minuteurs actifs des autres étapes que celle affichée (bandeau en haut de l'écran).
    var otherActiveTimers: [Int] { timers.active.filter { $0 != session.index } }

    /// Lance le minuteur de l'étape, puis programme la notification de fin si elle est autorisée.
    /// Premier minuteur : affiche d'abord l'explication (`showsPermissionExplanation`), la demande
    /// système suit `confirmPermission()`. Le minuteur tourne dans tous les cas.
    func startTimer(step: Int) async {
        guard let seconds = timerSeconds(at: step), timers.start(step: step, seconds: seconds, now: now()) else { return }
        switch await notifications.authorizationStatus() {
        case .authorized:
            await scheduleNotification(step: step)
        case .denied:
            notice = Self.deniedNotice
        case .notDetermined:
            if !stepsAwaitingPermission.contains(step) {
                stepsAwaitingPermission.append(step)
            }
            showsPermissionExplanation = true
        }
    }

    /// Après l'explication : demande l'autorisation système, puis programme les notifications en attente.
    func confirmPermission() async {
        showsPermissionExplanation = false
        let granted = await notifications.requestAuthorization()
        let waiting = stepsAwaitingPermission
        stepsAwaitingPermission = []
        guard granted else {
            notice = Self.deniedNotice
            return
        }
        for step in waiting {
            await scheduleNotification(step: step)
        }
    }

    /// L'utilisateur refuse l'explication : les minuteurs tournent sans notification.
    func declinePermission() {
        showsPermissionExplanation = false
        stepsAwaitingPermission = []
        notice = Self.deniedNotice
    }

    /// Met en pause et annule la notification prévue.
    func pauseTimer(step: Int) {
        guard timers.pause(step: step, now: now()) else { return }
        stepsAwaitingPermission.removeAll { $0 == step }
        notifications.cancel(ids: [Self.notificationId(step: step)])
    }

    /// Reprend et reprogramme la notification avec le temps restant.
    func resumeTimer(step: Int) async {
        guard timers.resume(step: step, now: now()) != nil else { return }
        guard await notifications.authorizationStatus() == .authorized else { return }
        await scheduleNotification(step: step)
    }

    /// Supprime le minuteur et sa notification.
    func cancelTimer(step: Int) {
        stepsAwaitingPermission.removeAll { $0 == step }
        guard timers.cancel(step: step) else { return }
        notifications.cancel(ids: [Self.notificationId(step: step)])
    }

    /// Retour au premier plan : le temps restant est recalculé depuis l'heure de fin.
    func refresh() {
        lastRefresh = now()
    }

    func dismissNotice() {
        notice = nil
    }

    /// Programme la notification de fin avec le temps restant (si le minuteur tourne encore).
    private func scheduleNotification(step: Int) async {
        guard timers.isActive(step: step), !timers.isPaused(step: step) else { return }
        let remaining = timers.remaining(step: step, at: now())
        guard remaining > 0 else { return }
        let id = Self.notificationId(step: step)
        do {
            try await notifications.schedule(
                id: id,
                title: Self.timerDoneTitle,
                body: "Étape \(step + 1) : \(title)",
                after: remaining
            )
        } catch {
            notice = Self.scheduleFailedNotice
            return
        }
        // Minuteur annulé ou mis en pause pendant la programmation : on retire la notification.
        if !timers.isActive(step: step) || timers.isPaused(step: step) {
            notifications.cancel(ids: [id])
        }
    }
}
