import Foundation
import JafatanCore

/// État de l'écran « Progression » (JAF-18) : pesées, courbe et moyenne mobile sur 7 jours.
///
/// - Une pesée par jour : la dernière saisie remplace la précédente du même jour.
/// - Chaque pesée est d'abord enregistrée sur l'iPhone (en attente), puis envoyée au serveur. Sans
///   réseau, elle reste affichée et l'envoi est retenté au prochain chargement ou au retour au premier plan.
/// - Bornes, moyenne mobile et variation sont calculées dans JafatanCore (jamais par l'IA).
/// - Bilan hebdomadaire (JAF-30) : bouton « Voir mon bilan », actif si le dernier bilan date d'au
///   moins 7 jours. Le serveur calcule tout en code ; après un bilan enregistré, le profil est
///   rechargé pour que les cibles et le prochain plan de repas utilisent les nouvelles calories.
@MainActor
final class ProgressViewModel: ObservableObject {
    static let offlineMessage = "Hors ligne : ta pesée est enregistrée sur ton iPhone, on la synchronise dès que le réseau revient."
    static let syncErrorMessage = "Ta pesée est bien enregistrée sur ton iPhone, mais l'envoi a échoué. On réessaie plus tard."
    static let loadErrorMessage = "Impossible de récupérer tes pesées pour l'instant. Réessaie dans un moment."
    static let emptyMessage = "Pas encore de pesée : enregistre la première pour suivre ta progression, chaque pas compte !"

    /// Historique affiché (serveur + pesées en attente), une par jour, du plus ancien au plus récent.
    @Published private(set) var weighIns: [WeighIn] = []
    /// Nombre de pesées pas encore envoyées au serveur.
    @Published private(set) var pendingCount = 0
    @Published var period: WeightPeriod = .month
    @Published private(set) var isLoading = false
    @Published private(set) var isOffline = false
    @Published private(set) var isSyncing = false
    @Published private(set) var errorMessage: String?

    // Saisie d'une pesée.
    @Published var isShowingEntry = false
    @Published var weightText = ""
    @Published var entryDate: Date
    @Published private(set) var entryError: String?

    // Bilan hebdomadaire (JAF-30).
    /// Jour du dernier bilan enregistré (`nil` : aucun bilan, ou pas encore lu).
    @Published private(set) var lastReviewDay: PlanDay?
    @Published private(set) var isReviewing = false
    /// Dernier bilan reçu, affiché dans la feuille.
    @Published private(set) var review: WeeklyReviewSummary?
    @Published var isShowingReview = false
    @Published private(set) var reviewError: String?

    private let ownerId: UUID
    private var goal: Goal
    private let service: WeighInService?
    private let store: WeighInStore
    private let reviewService: WeeklyReviewService?
    /// Appelé après un bilan enregistré : recharge le profil (nouvelles cibles).
    private let onReviewApplied: @MainActor () async -> Void
    private let now: () -> Date
    private let timeZone: TimeZone
    private var saved: SavedWeighIns

    init(
        ownerId: UUID,
        goal: Goal,
        service: WeighInService?,
        store: WeighInStore,
        reviewService: WeeklyReviewService? = nil,
        onReviewApplied: @escaping @MainActor () async -> Void = {},
        now: @escaping () -> Date = Date.init,
        timeZone: TimeZone = .current
    ) {
        self.ownerId = ownerId
        self.goal = goal
        self.service = service
        self.store = store
        self.reviewService = reviewService
        self.onReviewApplied = onReviewApplied
        self.now = now
        self.timeZone = timeZone
        self.entryDate = now()
        let saved = store.weighIns(for: ownerId) ?? .empty(ownerId: ownerId)
        self.saved = saved
        self.weighIns = saved.all
        self.pendingCount = saved.pending.count
    }

    var today: PlanDay { PlanDay(now(), in: timeZone) }

    // MARK: - Affichage

    var isEmpty: Bool { weighIns.isEmpty }

    /// Pesées de la période choisie.
    var visibleWeighIns: [WeighIn] {
        WeightTrend.filter(weighIns, period: period, today: today)
    }

    /// Moyenne mobile sur 7 jours, pour la période choisie.
    var trendPoints: [WeightTrendPoint] {
        WeightTrend.movingAverage(weighIns, period: period, today: today)
    }

    var latest: WeighIn? { weighIns.last }

    /// Dernier poids, par exemple « 72,5 kg ».
    var latestText: String? {
        latest.map { Self.kgText($0.weightKg) }
    }

    /// Variation depuis la première pesée, toujours encourageante, jamais culpabilisante.
    var changeText: String? {
        guard let change = WeightTrend.change(weighIns) else { return nil }
        let amount = Self.signedKgText(change)
        if abs(change) < 0.05 {
            return "Stable depuis le début : continue comme ça !"
        }
        let towardGoal = goal == .loseWeight ? change < 0 : change > 0
        if towardGoal {
            return "\(amount) depuis le début, bravo !"
        }
        return "\(amount) depuis le début : le poids fluctue, c'est normal. Garde le cap, tu es sur la bonne voie !"
    }

    /// Poids sur l'axe vertical : un peu de marge autour des valeurs affichées.
    var chartRange: ClosedRange<Double> {
        let values = visibleWeighIns.map(\.weightKg) + trendPoints.map(\.averageKg)
        guard let low = values.min(), let high = values.max() else { return 60...80 }
        return (low - 1).rounded(.down)...(high + 1).rounded(.up)
    }

    /// « 72,5 kg » (une décimale au plus, virgule française).
    static func kgText(_ value: Double) -> String {
        "\(NumberInput.format(value)) kg"
    }

    /// « −1,8 kg » ou « +0,6 kg » (signe moins typographique).
    static func signedKgText(_ value: Double) -> String {
        let sign = value < 0 ? "−" : "+"
        return "\(sign)\(NumberInput.format(abs(value))) kg"
    }

    /// La date du point sur la courbe (midi UTC du jour, pour ne pas dépendre du fuseau).
    static func chartDate(_ day: PlanDay) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12))
            ?? Date(timeIntervalSince1970: 0)
    }

    // MARK: - Saisie

    /// Ouvre la saisie, date du jour par défaut, poids prérempli avec la dernière pesée.
    func startEntry() {
        entryDate = now()
        weightText = latest.map { NumberInput.format($0.weightKg) } ?? ""
        entryError = nil
        isShowingEntry = true
    }

    /// Dernière date sélectionnable : aujourd'hui (pas de pesée dans le futur).
    var maxEntryDate: Date { now() }

    /// Enregistre la pesée saisie. Renvoie `true` si elle est valide (enregistrée sur l'iPhone).
    @discardableResult
    func saveEntry() async -> Bool {
        let weighIn: WeighIn
        do {
            weighIn = try WeighIn.entry(
                text: weightText,
                day: PlanDay(entryDate, in: timeZone),
                today: today,
                at: now()
            )
        } catch {
            entryError = (error as? LocalizedError)?.errorDescription ?? MealPlanServiceError.unknown.message
            return false
        }
        entryError = nil
        isShowingEntry = false
        persist(saved.adding(pending: weighIn))
        await syncPending()
        return true
    }

    /// L'objectif du profil a changé : le texte de variation suit.
    func update(goal: Goal) {
        self.goal = goal
        objectWillChange.send()
    }

    func dismissError() {
        errorMessage = nil
    }

    // MARK: - Bilan hebdomadaire (JAF-30)

    /// Le bilan est proposé seulement avec un serveur configuré.
    var isReviewAvailable: Bool { reviewService != nil }

    /// Bouton « Voir mon bilan » actif : aucun bilan, ou le dernier date d'au moins 7 jours.
    var canReview: Bool {
        reviewService != nil && !isReviewing && WeeklyReview.canReview(lastReview: lastReviewDay, today: today)
    }

    /// « Prochain bilan à partir du lundi 21 décembre », quand le bouton est inactif.
    var nextReviewText: String? {
        guard let lastReviewDay, !WeeklyReview.canReview(lastReview: lastReviewDay, today: today) else { return nil }
        return "Prochain bilan à partir du \(WeeklyReview.nextReviewDay(after: lastReviewDay).frenchLabel.lowercased())."
    }

    /// Lit le jour du dernier bilan. Hors ligne : on garde la valeur connue.
    func loadLastReview() async {
        guard let reviewService else { return }
        do {
            lastReviewDay = try await reviewService.lastReviewDay()
        } catch {
            // Sans réseau, le bouton reste dans son dernier état ; le serveur refuse de toute façon
            // un bilan trop rapproché.
        }
    }

    /// Demande le bilan au serveur (les pesées en attente sont d'abord envoyées), puis l'affiche.
    func requestReview() async {
        guard let reviewService, !isReviewing else { return }
        isReviewing = true
        reviewError = nil
        defer { isReviewing = false }
        await syncPending()
        do {
            let summary = try await reviewService.requestReview(today: today)
            review = summary
            isShowingReview = true
            if let day = summary.reviewedOn {
                lastReviewDay = day
                // Nouvelles cibles : le profil est relu (ajustement et poids mis à jour par le serveur).
                await onReviewApplied()
            }
        } catch {
            let reviewFailure = error as? WeeklyReviewError ?? .unknown
            if reviewFailure == .tooSoon { await loadLastReview() }
            reviewError = reviewFailure.message
        }
    }

    func dismissReviewError() {
        reviewError = nil
    }

    /// Titre de la feuille du bilan.
    static func reviewTitle(_ summary: WeeklyReviewSummary) -> String {
        switch summary.decision {
        case .tooFast: return "Tu avances vite !"
        case .stagnation: return "On relance la machine"
        case .none: return "Ton bilan de la semaine"
        case .insufficientData: return "Encore quelques pesées"
        }
    }

    /// « −1,1 kg en une semaine (moyenne sur 7 jours) », ou `nil` sans tendance.
    static func reviewChangeText(_ summary: WeeklyReviewSummary) -> String? {
        guard let change = summary.changeKg else { return nil }
        return "\(signedKgText(change)) en une semaine (moyenne sur 7 jours)"
    }

    /// « +100 kcal par jour » ou « Calories inchangées ».
    static func reviewDeltaText(_ summary: WeeklyReviewSummary) -> String {
        guard summary.deltaKcal != 0 else { return "Calories inchangées" }
        let sign = summary.deltaKcal < 0 ? "−" : "+"
        return "\(sign)\(abs(summary.deltaKcal)) kcal par jour"
    }

    /// « 2444 kcal par jour » : les cibles utilisées par le prochain plan de repas.
    static func reviewCaloriesText(_ summary: WeeklyReviewSummary) -> String {
        "\(summary.caloriesKcal) kcal par jour"
    }

    // MARK: - Chargement et synchronisation

    /// Envoie les pesées en attente, puis relit l'historique du serveur (les pesées en attente gagnent
    /// pour leur jour).
    func load() async {
        guard let service else { return }
        if weighIns.isEmpty { isLoading = true }
        defer { isLoading = false }
        await syncPending()
        do {
            let rows = try await service.fetchAll()
            // Une ligne hors bornes (impossible avec la contrainte SQL) est ignorée plutôt qu'affichée.
            let server = rows.compactMap { try? $0.weighIn() }
            isOffline = false
            errorMessage = nil
            persist(saved.replacingSynced(server))
        } catch {
            let serviceError = error as? MealPlanServiceError ?? .unknown
            isOffline = serviceError == .network
            if !isOffline, weighIns.isEmpty { errorMessage = Self.loadErrorMessage }
        }
        await loadLastReview()
    }

    /// Envoie les pesées en attente (après une saisie, au chargement ou au retour au premier plan).
    func syncPending() async {
        guard let service, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        while let next = saved.pending.first {
            do {
                try await service.save(WeighInRow(next))
            } catch {
                let serviceError = error as? MealPlanServiceError ?? .unknown
                isOffline = serviceError == .network
                errorMessage = isOffline ? nil : Self.syncErrorMessage
                return
            }
            isOffline = false
            persist(saved.markingSent(next))
        }
    }

    private func persist(_ updated: SavedWeighIns) {
        saved = updated
        weighIns = updated.all
        pendingCount = updated.pending.count
        try? store.save(updated)
    }
}
