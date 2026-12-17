import XCTest
import JafatanCore
@testable import Jafatan

/// Liste de courses enregistrée en mémoire pour les tests.
final class InMemoryShoppingListStore: ShoppingListStore {
    var stored: SavedShoppingList?
    private(set) var saveCount = 0

    init(stored: SavedShoppingList? = nil) {
        self.stored = stored
    }

    func load() throws -> SavedShoppingList? { stored }

    func save(_ list: SavedShoppingList) throws {
        saveCount += 1
        stored = list
    }

    func delete() throws { stored = nil }
}

/// Faux serveur `shopping_lists` : ligne programmable, panne réseau simulée, écritures enregistrées.
final class FakeShoppingListService: ShoppingListService {
    /// Dernière liste « en base ».
    var row: ShoppingListRow?
    /// Simule l'absence de réseau : chaque appel lève `MealPlanServiceError.network`.
    var isOffline = false
    var saveError: MealPlanServiceError?

    private(set) var latestCount = 0
    private(set) var saved: [ShoppingListRow] = []

    init(row: ShoppingListRow? = nil) {
        self.row = row
    }

    func latest() async throws -> ShoppingListRow? {
        latestCount += 1
        if isOffline { throw MealPlanServiceError.network }
        return row
    }

    func save(_ row: ShoppingListRow) async throws {
        if isOffline { throw MealPlanServiceError.network }
        if let saveError { throw saveError }
        saved.append(row)
        self.row = row
    }
}

@MainActor
final class ShoppingListViewModelTests: XCTestCase {

    private let owner = UUID()
    private let listId = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!
    private let utc = TimeZone(secondsFromGMT: 0)!
    /// Nouvelle horloge pour chaque test (XCTest crée une instance par test).
    private let clock = FakeClock(MealFixtures.mondayNoon)

    private func makeViewModel(
        service: ShoppingListService? = FakeShoppingListService(),
        store: InMemoryShoppingListStore = InMemoryShoppingListStore(),
        plan: StoredMealPlan? = MealFixtures.plan()
    ) -> ShoppingListViewModel {
        let clock = self.clock
        var ids = [listId]
        return ShoppingListViewModel(
            ownerId: owner,
            service: service,
            store: store,
            mealPlan: { plan },
            now: { clock.now },
            timeZone: utc,
            makeId: { ids.isEmpty ? UUID() : ids.removeFirst() }
        )
    }

    /// Liste déjà enregistrée : courgette (non cochée), riz (coché).
    private func savedList(updatedAt: Date = MealFixtures.mondayNoon, needsSync: Bool = false,
                           start: PlanDay = MealFixtures.monday, days: Int = 3) -> SavedShoppingList {
        SavedShoppingList(
            id: listId, ownerId: owner, shoppingDate: start, days: days,
            lines: [
                ShoppingLine(id: "food-2-mass", foodId: 2, name: "Courgette", quantity: 180, unit: .g, aisle: .fruitsVegetables),
                ShoppingLine(id: "food-1-mass", foodId: 1, name: "Riz cuit", quantity: 150, unit: .g, aisle: .grocery, checked: true),
            ],
            updatedAt: updatedAt, needsSync: needsSync)
    }

    // MARK: - Choix de la période

    func testDefaultsToTodayAndSevenDaysWithTwoWeeksOfDates() {
        let viewModel = makeViewModel()
        XCTAssertNil(viewModel.list)
        XCTAssertEqual(viewModel.shoppingDate, MealFixtures.monday)
        XCTAssertEqual(viewModel.days, 7)
        XCTAssertEqual(viewModel.dateChoices.count, 14)
        XCTAssertEqual(viewModel.dateChoices.first, MealFixtures.monday)
        XCTAssertEqual(viewModel.dayChoices, Array(1...14))
        XCTAssertTrue(viewModel.dayChoices.allSatisfy { viewModel.isDayChoiceEnabled($0) })
        XCTAssertFalse(viewModel.isDayChoiceEnabled(0))
        XCTAssertFalse(viewModel.isDayChoiceEnabled(15))
        XCTAssertTrue(viewModel.canGenerate)
    }

    func testRestoresDateAndDaysOfSavedListButNotAPastDate() {
        let tuesday = MealFixtures.monday.adding(days: 1)
        let store = InMemoryShoppingListStore(stored: savedList(start: tuesday, days: 4))
        let viewModel = makeViewModel(store: store)
        XCTAssertEqual(viewModel.shoppingDate, tuesday)
        XCTAssertEqual(viewModel.days, 4)

        let past = InMemoryShoppingListStore(stored: savedList(start: MealFixtures.monday.adding(days: -3)))
        XCTAssertEqual(makeViewModel(store: past).shoppingDate, MealFixtures.monday)
    }

    func testOtherAccountListIsNotShown() {
        let other = SavedShoppingList(id: UUID(), ownerId: UUID(), shoppingDate: MealFixtures.monday, days: 3,
                                      lines: [], updatedAt: MealFixtures.mondayNoon, needsSync: false)
        XCTAssertNil(makeViewModel(store: InMemoryShoppingListStore(stored: other)).list)
    }

    func testCoverageNoteWhenPeriodGoesBeyondPlannedDays() {
        let viewModel = makeViewModel()
        viewModel.days = 7
        XCTAssertNil(viewModel.planCoverageNote)
        viewModel.days = 8
        XCTAssertEqual(viewModel.planCoverageNote, ShoppingListViewModel.partialPlanNote)
        viewModel.days = 2
        viewModel.shoppingDate = MealFixtures.monday.adding(days: 6)
        XCTAssertEqual(viewModel.planCoverageNote, ShoppingListViewModel.partialPlanNote)
    }

    // MARK: - Génération

    func testGenerationRespectsThePeriod() async {
        let service = FakeShoppingListService()
        let store = InMemoryShoppingListStore()
        let viewModel = makeViewModel(service: service, store: store)

        // Lundi seul : petit-déjeuner (100 g de courgette) + déjeuner 1,5 portion du bol (150 g de riz,
        // 75 g de courgette) ; le dîner remplacé ne compte pas. Courgette 175 g → 180 g.
        viewModel.days = 1
        await viewModel.requestGenerate()

        let list = try? XCTUnwrap(viewModel.list)
        XCTAssertEqual(list?.shoppingDate, MealFixtures.monday)
        XCTAssertEqual(list?.days, 1)
        XCTAssertEqual(viewModel.sections.map(\.aisle), [.fruitsVegetables, .grocery])
        XCTAssertEqual(list?.lines.map(\.id), ["food-2-mass", "food-1-mass"])
        XCTAssertEqual(list?.lines.map(\.quantity), [180, 150])
        XCTAssertEqual(list?.lines.allSatisfy { !$0.checked }, true)
        XCTAssertEqual(list?.id, listId)
        XCTAssertNil(viewModel.errorMessage)

        // Enregistrée sur l'iPhone et envoyée.
        XCTAssertEqual(store.stored, list)
        XCTAssertEqual(store.stored?.needsSync, false)
        XCTAssertEqual(service.saved.count, 1)
        XCTAssertEqual(service.saved.last?.items.map(\.quantity), [180, 150])
    }

    func testGenerationOnTwoDaysAddsTuesday() async {
        let viewModel = makeViewModel()
        viewModel.days = 2
        await viewModel.generate()
        // Mardi : 2 portions de courgette vapeur (200 g) → 375 g → 380 g.
        XCTAssertEqual(viewModel.list?.lines.first?.quantity, 380)
        XCTAssertEqual(ShoppingListViewModel.quantityText(viewModel.list!.lines[0]), "380 g")
    }

    func testPeriodAfterPlanGivesEmptyList() async {
        let viewModel = makeViewModel()
        viewModel.shoppingDate = MealFixtures.monday.adding(days: 7)
        await viewModel.generate()
        XCTAssertEqual(viewModel.list?.lines, [])
        XCTAssertEqual(viewModel.progressText, nil)
    }

    func testWithoutPlanInvitesToGenerateMenus() async {
        let service = FakeShoppingListService()
        let store = InMemoryShoppingListStore()
        let viewModel = makeViewModel(service: service, store: store, plan: nil)

        await viewModel.requestGenerate()

        XCTAssertEqual(viewModel.errorMessage, ShoppingListViewModel.noPlanMessage)
        XCTAssertNil(viewModel.list)
        XCTAssertNil(store.stored)
        XCTAssertTrue(service.saved.isEmpty)
    }

    func testRegenerateAsksConfirmationThenResetsCheckboxesAndKeepsId() async {
        let store = InMemoryShoppingListStore(stored: savedList())
        let viewModel = makeViewModel(store: store)

        await viewModel.requestGenerate()
        XCTAssertTrue(viewModel.isConfirmingRegenerate)
        XCTAssertEqual(viewModel.list, savedList(), "rien ne change avant la confirmation")

        clock.advance(60)
        await viewModel.generate()
        XCTAssertFalse(viewModel.isConfirmingRegenerate)
        XCTAssertEqual(viewModel.list?.id, listId)
        XCTAssertEqual(viewModel.list?.checkedCount, 0)
        XCTAssertEqual(viewModel.list?.days, 3, "période reprise de la liste enregistrée")
        XCTAssertEqual(viewModel.list?.updatedAt, MealFixtures.mondayNoon.addingTimeInterval(60))
    }

    // MARK: - Cocher, hors ligne et synchronisation

    func testCheckingPersistsAcrossRestart() async {
        let store = InMemoryShoppingListStore()
        let service = FakeShoppingListService()
        let viewModel = makeViewModel(service: service, store: store)
        viewModel.days = 1
        await viewModel.generate()

        clock.advance(30)
        await viewModel.toggle("food-1-mass")

        XCTAssertEqual(viewModel.list?.checkedCount, 1)
        XCTAssertEqual(viewModel.progressText, "1 / 2 articles dans le panier")
        XCTAssertEqual(service.saved.last?.items.first { $0.id == "food-1-mass" }?.checked, true)

        // Redémarrage : un nouveau ViewModel relit l'iPhone, même sans réseau.
        let offline = FakeShoppingListService()
        offline.isOffline = true
        let restarted = makeViewModel(service: offline, store: store)
        XCTAssertEqual(restarted.list?.lines.first { $0.id == "food-1-mass" }?.checked, true)
        await restarted.load()
        XCTAssertEqual(restarted.list?.checkedCount, 1)
        XCTAssertTrue(restarted.isOffline)
    }

    func testOfflineCheckIsKeptThenSyncedWhenBackOnline() async {
        let service = FakeShoppingListService()
        let store = InMemoryShoppingListStore(stored: savedList())
        let viewModel = makeViewModel(service: service, store: store)
        service.isOffline = true

        clock.advance(10)
        await viewModel.toggle("food-2-mass")

        XCTAssertEqual(viewModel.list?.lines.first?.checked, true, "la case reste cochée sans réseau")
        XCTAssertEqual(store.stored?.lines.first?.checked, true)
        XCTAssertEqual(store.stored?.needsSync, true)
        XCTAssertTrue(viewModel.isOffline)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertTrue(service.saved.isEmpty)

        // Retour du réseau (retour au premier plan).
        service.isOffline = false
        await viewModel.syncPending()

        XCTAssertFalse(viewModel.isOffline)
        XCTAssertEqual(store.stored?.needsSync, false)
        XCTAssertEqual(service.saved.count, 1)
        XCTAssertEqual(service.saved.last?.items.first?.checked, true)
        XCTAssertEqual(service.saved.last?.updatedAt, MealFixtures.mondayNoon.addingTimeInterval(10))
    }

    func testLoadPushesPendingListInsteadOfOverwritingIt() async {
        // Le serveur a une version plus ancienne ; l'iPhone a une case cochée hors ligne.
        let older = ShoppingListRow(savedList(updatedAt: MealFixtures.mondayNoon.addingTimeInterval(-3600)))
        let service = FakeShoppingListService(row: older)
        let pending = savedList(needsSync: true).toggling("food-2-mass", at: MealFixtures.mondayNoon)
        let store = InMemoryShoppingListStore(stored: pending)
        let viewModel = makeViewModel(service: service, store: store)

        await viewModel.load()

        XCTAssertEqual(service.latestCount, 0)
        XCTAssertEqual(service.saved.last, ShoppingListRow(pending))
        XCTAssertEqual(viewModel.list?.lines.first?.checked, true)
        XCTAssertEqual(store.stored?.needsSync, false)
    }

    func testLoadAdoptsNewerServerList() async {
        let newer = ShoppingListRow(savedList(updatedAt: MealFixtures.mondayNoon.addingTimeInterval(600))
            .toggling("food-2-mass", at: MealFixtures.mondayNoon.addingTimeInterval(600)))
        let service = FakeShoppingListService(row: newer)
        let store = InMemoryShoppingListStore(stored: savedList())
        let viewModel = makeViewModel(service: service, store: store)

        await viewModel.load()

        XCTAssertEqual(viewModel.list, newer.list(ownerId: owner))
        XCTAssertEqual(store.stored?.needsSync, false)
        XCTAssertEqual(viewModel.list?.checkedCount, 2)
        XCTAssertTrue(service.saved.isEmpty)
    }

    func testLoadKeepsLocalListWhenServerIsNotNewer() async {
        let service = FakeShoppingListService(row: ShoppingListRow(savedList()))
        let store = InMemoryShoppingListStore(stored: savedList())
        let viewModel = makeViewModel(service: service, store: store)

        await viewModel.load()

        XCTAssertEqual(viewModel.list, savedList())
        XCTAssertEqual(store.saveCount, 0)
        XCTAssertFalse(viewModel.isOffline)
    }

    func testLoadShowsServerListOnNewIphone() async {
        let service = FakeShoppingListService(row: ShoppingListRow(savedList()))
        let viewModel = makeViewModel(service: service)
        await viewModel.load()
        XCTAssertEqual(viewModel.list, savedList())
    }

    func testServerErrorKeepsListWithMessage() async {
        let service = FakeShoppingListService()
        service.saveError = .unknown
        let store = InMemoryShoppingListStore(stored: savedList())
        let viewModel = makeViewModel(service: service, store: store)

        await viewModel.toggle("food-2-mass")

        XCTAssertEqual(viewModel.errorMessage, ShoppingListViewModel.syncErrorMessage)
        XCTAssertFalse(viewModel.isOffline)
        XCTAssertEqual(store.stored?.needsSync, true)
        XCTAssertEqual(store.stored?.lines.first?.checked, true)
    }

    func testWorksWithoutServerConfiguration() async {
        let store = InMemoryShoppingListStore()
        let viewModel = makeViewModel(service: nil, store: store)
        await viewModel.generate()
        await viewModel.toggle("food-1-mass")
        XCTAssertEqual(store.stored?.checkedCount, 1)
        XCTAssertEqual(store.stored?.needsSync, true)
    }

    // MARK: - Ajout manuel

    func testAddManualItem() async {
        let service = FakeShoppingListService()
        let store = InMemoryShoppingListStore(stored: savedList())
        let viewModel = makeViewModel(service: service, store: store)

        viewModel.newItemName = "   "
        let refused = await viewModel.addManualItem()
        XCTAssertFalse(refused)
        XCTAssertEqual(viewModel.errorMessage, ShoppingListError.emptyItemName.errorDescription)
        XCTAssertEqual(viewModel.list?.lines.count, 2)

        viewModel.newItemName = String(repeating: "a", count: 61)
        let tooLong = await viewModel.addManualItem()
        XCTAssertFalse(tooLong)
        XCTAssertEqual(viewModel.errorMessage, ShoppingListError.itemNameTooLong.errorDescription)

        viewModel.newItemName = " Éponges "
        let added = await viewModel.addManualItem()
        XCTAssertTrue(added)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.newItemName, "")
        let line = viewModel.list?.lines.last
        XCTAssertEqual(line?.name, "Éponges")
        XCTAssertEqual(line?.aisle, .grocery)
        XCTAssertNil(line.flatMap(ShoppingListViewModel.quantityText))
        XCTAssertEqual(viewModel.sections.last?.lines.last?.name, "Éponges")
        XCTAssertEqual(service.saved.last?.items.last?.name, "Éponges")
        XCTAssertEqual(store.stored?.needsSync, false)
    }

    // MARK: - Textes

    func testTexts() {
        let viewModel = makeViewModel(store: InMemoryShoppingListStore(stored: savedList()))
        XCTAssertEqual(viewModel.listPeriodText, "Courses du Lundi 21 décembre · 3 jours de repas")
        XCTAssertEqual(viewModel.progressText, "1 / 2 articles dans le panier")
        XCTAssertEqual(ShoppingListViewModel.dayCountText(1), "1 jour")
        XCTAssertEqual(ShoppingListViewModel.dayCountText(14), "14 jours")
        XCTAssertEqual(ShoppingListViewModel.dateText(MealFixtures.monday, today: MealFixtures.monday),
                       "Aujourd'hui · Lundi 21 décembre")
        XCTAssertEqual(ShoppingListViewModel.dateText(MealFixtures.monday.adding(days: 1), today: MealFixtures.monday),
                       "Demain · Mardi 22 décembre")
        let eggs = ShoppingLine(id: "food-3-piece", foodId: 3, name: "Œufs", quantity: 3, unit: .piece, aisle: .dairyEggs)
        XCTAssertEqual(ShoppingListViewModel.quantityText(eggs), "3 pièces")
        let milk = ShoppingLine(id: "food-4-volume", foodId: 4, name: "Lait", quantity: 1.5, unit: .l, aisle: .dairyEggs)
        XCTAssertEqual(ShoppingListViewModel.quantityText(milk), "1,5 l")
    }
}
