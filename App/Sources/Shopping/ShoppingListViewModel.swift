import Foundation
import JafatanCore

/// État de l'écran « Liste de courses » (JAF-27).
///
/// - La liste est générée en code (`ShoppingListCalculator`) depuis le plan de repas, pour la date des
///   courses et le nombre de jours choisis ; aucun appel à l'IA.
/// - Chaque changement (génération, case cochée, article ajouté) est d'abord enregistré sur l'iPhone
///   (`needsSync`), puis envoyé au serveur. Sans réseau, la liste reste utilisable et l'envoi est
///   retenté au prochain chargement ou au retour au premier plan (le dernier écrit gagne).
@MainActor
final class ShoppingListViewModel: ObservableObject {
    static let defaultDays = 7
    static let offlineMessage = "Hors ligne : ta liste est enregistrée sur ton iPhone, on la synchronise dès que le réseau revient."
    static let noPlanMessage = "Génère d'abord tes menus de la semaine : ta liste de courses se remplira toute seule !"
    static let partialPlanNote = "Seuls les repas déjà prévus sont comptés."
    static let emptyListMessage = "Aucun repas prévu à acheter sur cette période. Ajoute tes articles à la main ou change de dates."
    static let syncErrorMessage = "Ta liste est bien enregistrée sur ton iPhone, mais l'envoi a échoué. On réessaie plus tard."

    @Published private(set) var list: SavedShoppingList?
    /// Date des courses choisie : premier jour (inclus) de la période.
    @Published var shoppingDate: PlanDay
    /// Nombre de jours de repas couverts choisi.
    @Published var days: Int
    /// Nom de l'article en cours d'ajout.
    @Published var newItemName = ""
    /// `true` quand il faut confirmer le remplacement de la liste existante.
    @Published var isConfirmingRegenerate = false
    @Published private(set) var isOffline = false
    @Published private(set) var isSyncing = false
    @Published private(set) var errorMessage: String?

    private let ownerId: UUID
    private let service: ShoppingListService?
    private let store: ShoppingListStore
    private let mealPlan: @MainActor () -> StoredMealPlan?
    private let now: () -> Date
    private let timeZone: TimeZone
    private let makeId: () -> UUID

    init(
        ownerId: UUID,
        service: ShoppingListService?,
        store: ShoppingListStore,
        mealPlan: @escaping @MainActor () -> StoredMealPlan?,
        now: @escaping () -> Date = Date.init,
        timeZone: TimeZone = .current,
        makeId: @escaping () -> UUID = UUID.init
    ) {
        self.ownerId = ownerId
        self.service = service
        self.store = store
        self.mealPlan = mealPlan
        self.now = now
        self.timeZone = timeZone
        self.makeId = makeId
        let saved = store.list(for: ownerId)
        let today = PlanDay(now(), in: timeZone)
        if let saved, ShoppingPeriod.isValidStart(saved.shoppingDate, today: today) {
            self.shoppingDate = saved.shoppingDate
        } else {
            self.shoppingDate = today
        }
        self.days = saved.map(\.days) ?? ShoppingListViewModel.defaultDays
        self.list = saved
    }

    // MARK: - Choix de la période

    var today: PlanDay { PlanDay(now(), in: timeZone) }

    /// Dates de courses proposées : d'aujourd'hui à aujourd'hui + 13 jours.
    var dateChoices: [PlanDay] { ShoppingPeriod.startChoices(today: today) }

    /// Nombres de jours proposés (les choix invalides sont grisés).
    var dayChoices: [Int] { Array(ShoppingPeriod.allowedDays) }

    func isDayChoiceEnabled(_ days: Int) -> Bool {
        ShoppingPeriod(start: shoppingDate, days: days).isValid
    }

    var period: ShoppingPeriod { ShoppingPeriod(start: shoppingDate, days: days) }

    var canGenerate: Bool {
        period.isValid && ShoppingPeriod.isValidStart(shoppingDate, today: today)
    }

    /// Aide affichée quand la période choisie déborde des jours du plan de repas.
    var planCoverageNote: String? {
        guard let plan = mealPlan(), canGenerate else { return nil }
        let planned = Set(plan.planDays)
        let covered = (0..<days).allSatisfy { planned.contains(shoppingDate.adding(days: $0)) }
        return covered ? nil : Self.partialPlanNote
    }

    static func dayCountText(_ days: Int) -> String {
        days > 1 ? "\(days) jours" : "1 jour"
    }

    static func dateText(_ day: PlanDay, today: PlanDay) -> String {
        if day == today { return "Aujourd'hui · \(day.frenchLabel)" }
        if day == today.adding(days: 1) { return "Demain · \(day.frenchLabel)" }
        return day.frenchLabel
    }

    // MARK: - Génération

    /// « Générer ma liste » : demande confirmation si une liste existe déjà (ses cases seront remises
    /// à zéro), sinon génère tout de suite.
    func requestGenerate() async {
        if list != nil {
            isConfirmingRegenerate = true
        } else {
            await generate()
        }
    }

    /// Calcule la liste des repas prévus sur la période choisie, l'enregistre puis l'envoie.
    func generate() async {
        isConfirmingRegenerate = false
        guard canGenerate else {
            errorMessage = ShoppingListError.invalidPeriod.errorDescription
            return
        }
        guard let plan = mealPlan() else {
            errorMessage = Self.noPlanMessage
            return
        }
        let sections: [ShoppingSection]
        do {
            sections = try ShoppingListCalculator.list(plan: plan, period: period, today: today)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? MealPlanServiceError.unknown.message
            return
        }
        errorMessage = nil
        // Même identifiant que la liste précédente : une seule liste par compte sur le serveur.
        let generated = SavedShoppingList(
            id: list?.id ?? makeId(),
            ownerId: ownerId,
            period: period,
            sections: sections,
            updatedAt: now()
        )
        persist(generated)
        await syncPending()
    }

    // MARK: - Au magasin

    /// Coche ou décoche une ligne : enregistrée tout de suite sur l'iPhone, puis envoyée.
    func toggle(_ lineId: String) async {
        guard let list else { return }
        let updated = list.toggling(lineId, at: now())
        guard updated != list else { return }
        persist(updated)
        await syncPending()
    }

    /// Ajoute l'article saisi (rayon « Épicerie »). Renvoie `true` s'il a été ajouté.
    @discardableResult
    func addManualItem() async -> Bool {
        guard let list else { return false }
        do {
            let updated = try list.addingManual(name: newItemName, id: makeId(), at: now())
            errorMessage = nil
            newItemName = ""
            persist(updated)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? MealPlanServiceError.unknown.message
            return false
        }
        await syncPending()
        return true
    }

    var sections: [ShoppingLineSection] { list?.sections ?? [] }

    /// Texte de progression, par exemple « 3 / 12 articles dans le panier ».
    var progressText: String? {
        guard let list, !list.lines.isEmpty else { return nil }
        return "\(list.checkedCount) / \(list.lines.count) articles dans le panier"
    }

    /// Période de la liste affichée, par exemple « Courses du Lundi 21 décembre · 7 jours de repas ».
    var listPeriodText: String? {
        guard let list else { return nil }
        return "Courses du \(list.shoppingDate.frenchLabel) · \(Self.dayCountText(list.days)) de repas"
    }

    /// Quantité affichée d'une ligne (« 500 g », « 1,5 kg », « 3 pièces »), `nil` pour un article
    /// ajouté à la main.
    static func quantityText(_ line: ShoppingLine) -> String? {
        guard let quantity = line.quantity, let unit = line.unit else { return nil }
        return MealPlanCalculator.quantityText(quantity, unit: unit)
    }

    func dismissError() {
        errorMessage = nil
    }

    // MARK: - Chargement et synchronisation

    /// Affiche la liste de l'iPhone, puis : si elle attend un envoi, l'envoie ; sinon relit la
    /// dernière liste du serveur et la garde si elle est plus récente.
    func load() async {
        if list == nil { list = store.list(for: ownerId) }
        guard let service else { return }
        if list?.needsSync == true {
            await syncPending()
            return
        }
        do {
            let remote = try await service.latest()
            isOffline = false
            // Une modification locale a pu arriver pendant l'appel : elle gagne.
            guard let remote, list?.needsSync != true else { return }
            if let local = list, remote.updatedAt.timeIntervalSince(local.updatedAt) <= 0.001 { return }
            persist(remote.list(ownerId: ownerId))
        } catch {
            isOffline = (error as? MealPlanServiceError) == .network
        }
    }

    /// Envoie la liste si elle a des modifications en attente (après un changement, au chargement ou
    /// au retour au premier plan). Recommence tant que de nouvelles modifications arrivent pendant l'envoi.
    func syncPending() async {
        guard let service, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        while let pending = list, pending.needsSync {
            do {
                try await service.save(ShoppingListRow(pending))
            } catch {
                let serviceError = error as? MealPlanServiceError ?? .unknown
                isOffline = serviceError == .network
                if !isOffline { errorMessage = Self.syncErrorMessage }
                return
            }
            isOffline = false
            if list == pending {
                persist(pending.with(needsSync: false))
            }
        }
    }

    private func persist(_ updated: SavedShoppingList) {
        list = updated
        try? store.save(updated)
    }
}
