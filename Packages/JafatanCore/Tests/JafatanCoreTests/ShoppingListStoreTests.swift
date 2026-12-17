import Foundation
import XCTest
@testable import JafatanCore

final class ShoppingListStoreTests: XCTestCase {

    private var directory: URL!
    private let owner = UUID()
    private let listId = UUID()
    private let start = PlanDay(string: "2026-12-21")!
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("JafatanCoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeStore() -> FileShoppingListStore {
        FileShoppingListStore(fileURL: directory.appendingPathComponent("sub/shopping-list.json"))
    }

    /// Rayons calculés : épicerie (solide 500 g, solide 2 pièces) puis produits laitiers (lait 1,5 l, œufs 3).
    private func sampleSections() -> [ShoppingSection] {
        [
            ShoppingSection(aisle: .dairyEggs, items: [
                ShoppingItem(food: TestFoods.milk, quantity: 1.5, unit: .l),
                ShoppingItem(food: TestFoods.egg, quantity: 3, unit: .piece),
            ]),
            ShoppingSection(aisle: .grocery, items: [
                ShoppingItem(food: TestFoods.solid, quantity: 500, unit: .g),
                ShoppingItem(food: TestFoods.solid, quantity: 2, unit: .piece),
            ]),
        ]
    }

    private func sampleList() -> SavedShoppingList {
        SavedShoppingList(id: listId, ownerId: owner, period: ShoppingPeriod(start: start, days: 5),
                          sections: sampleSections(), updatedAt: t0)
    }

    // MARK: - Conversion des rayons calculés

    func testNewListKeepsAisleOrderAndHasStableIds() {
        let list = sampleList()
        XCTAssertEqual(list.shoppingDate, start)
        XCTAssertEqual(list.days, 5)
        XCTAssertTrue(list.needsSync)
        XCTAssertEqual(list.lines.map(\.id), ["food-4-volume", "food-3-piece", "food-1-mass", "food-1-piece"])
        XCTAssertEqual(list.lines.map(\.checked), [false, false, false, false])
        XCTAssertEqual(list.lines[0].quantity, 1.5)
        XCTAssertEqual(list.lines[0].unit, .l)
        XCTAssertEqual(list.lines[0].name, "Lait de test")
        XCTAssertEqual(list.lines[0].aisle, .dairyEggs)
        XCTAssertEqual(list.sections.map(\.aisle), [.dairyEggs, .grocery])
        // Même calcul, mêmes identifiants : g et kg partagent la famille « mass ».
        let again = ShoppingLine(item: ShoppingItem(food: TestFoods.solid, quantity: 1.2, unit: .kg))
        XCTAssertEqual(again.id, "food-1-mass")
    }

    // MARK: - Cocher

    func testToggleChecksThenUnchecksAndMarksForSync() {
        let synced = sampleList().with(needsSync: false)
        let later = t0.addingTimeInterval(60)
        let checked = synced.toggling("food-3-piece", at: later)
        XCTAssertTrue(checked.lines[1].checked)
        XCTAssertEqual(checked.checkedCount, 1)
        XCTAssertTrue(checked.needsSync)
        XCTAssertEqual(checked.updatedAt, later)
        let unchecked = checked.toggling("food-3-piece", at: later.addingTimeInterval(1))
        XCTAssertFalse(unchecked.lines[1].checked)
        XCTAssertEqual(unchecked.checkedCount, 0)
    }

    func testToggleUnknownLineChangesNothing() {
        let list = sampleList().with(needsSync: false)
        XCTAssertEqual(list.toggling("inconnu", at: t0.addingTimeInterval(5)), list)
    }

    // MARK: - Ajout manuel

    func testAddManualTrimsNameAndGoesToGroceryAfterComputedItems() throws {
        let lineId = UUID()
        let list = try sampleList().with(needsSync: false)
            .addingManual(name: "  Éponges  ", id: lineId, at: t0.addingTimeInterval(10))
        let added = try XCTUnwrap(list.lines.last)
        XCTAssertEqual(added.name, "Éponges")
        XCTAssertEqual(added.id, "manual-\(lineId.uuidString.lowercased())")
        XCTAssertTrue(added.manual)
        XCTAssertNil(added.quantity)
        XCTAssertNil(added.unit)
        XCTAssertNil(added.foodId)
        XCTAssertEqual(added.aisle, .grocery)
        XCTAssertFalse(added.checked)
        XCTAssertTrue(list.needsSync)
        XCTAssertEqual(list.sections.last?.lines.map(\.id), ["food-1-mass", "food-1-piece", added.id])
    }

    func testAddManualRejectsEmptyBlankAndTooLongNames() {
        let list = sampleList()
        for name in ["", "   ", "\n\t"] {
            XCTAssertThrowsError(try list.addingManual(name: name, id: UUID(), at: t0), "« \(name) »") { error in
                XCTAssertEqual(error as? ShoppingListError, .emptyItemName)
            }
        }
        let tooLong = String(repeating: "é", count: SavedShoppingList.maxNameLength + 1)
        XCTAssertThrowsError(try list.addingManual(name: tooLong, id: UUID(), at: t0)) { error in
            XCTAssertEqual(error as? ShoppingListError, .itemNameTooLong)
        }
        let maxLength = String(repeating: "é", count: SavedShoppingList.maxNameLength)
        XCTAssertNoThrow(try list.addingManual(name: maxLength, id: UUID(), at: t0))
    }

    func testAddManualRefusedWhenListIsFull() throws {
        var list = sampleList()
        while list.lines.count < SavedShoppingList.maxLines {
            list = try list.addingManual(name: "Article", id: UUID(), at: t0)
        }
        XCTAssertThrowsError(try list.addingManual(name: "Encore un", id: UUID(), at: t0)) { error in
            XCTAssertEqual(error as? ShoppingListError, .tooManyItems)
        }
    }

    func testErrorMessagesAreInFrench() {
        XCTAssertEqual(ShoppingListError.emptyItemName.errorDescription, "Écris le nom de l'article à ajouter.")
        XCTAssertEqual(ShoppingListError.itemNameTooLong.errorDescription, "Nom trop long : 60 caractères maximum.")
        XCTAssertNotNil(ShoppingListError.tooManyItems.errorDescription)
    }

    // MARK: - Ligne serveur

    func testRowRoundTripUsesDatabaseKeysAndDropsSyncFlag() throws {
        let list = try sampleList().toggling("food-4-volume", at: t0)
            .addingManual(name: "Pain", id: UUID(), at: t0)
        let row = ShoppingListRow(list)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let text = String(data: try encoder.encode(row), encoding: .utf8) ?? ""
        for key in ["\"shopping_date\":\"2026-12-21\"", "\"days\":5", "\"items\"", "\"updated_at\"", "\"food_id\":4"] {
            XCTAssertTrue(text.contains(key), "\(key) absent de \(text)")
        }
        XCTAssertFalse(text.contains("needs"), text)
        XCTAssertFalse(text.contains("owner"), text)
        XCTAssertFalse(text.contains("user_id"), text)
        let decoded = try JSONDecoder().decode(ShoppingListRow.self, from: try encoder.encode(row))
        XCTAssertEqual(decoded, row)
        XCTAssertEqual(decoded.list(ownerId: owner), list.with(needsSync: false))
    }

    func testRowDecodesDatabaseItems() throws {
        let json = """
        {"id": "\(listId.uuidString)", "shopping_date": "2026-12-21", "days": 3, "updated_at": 0,
         "items": [{"id": "food-1-mass", "food_id": 1, "name": "Riz", "quantity": 500, "unit": "g",
                    "aisle": "grocery", "checked": true, "manual": false},
                   {"id": "manual-x", "name": "Pain", "aisle": "grocery", "checked": false, "manual": true}]}
        """.data(using: .utf8)!
        let row = try JSONDecoder().decode(ShoppingListRow.self, from: json)
        XCTAssertEqual(row.items.count, 2)
        XCTAssertTrue(row.items[0].checked)
        XCTAssertNil(row.items[1].foodId)
        XCTAssertNil(row.items[1].quantity)
    }

    // MARK: - Stockage fichier

    func testMissingFileReturnsNil() throws {
        XCTAssertNil(try makeStore().load())
        XCTAssertNil(makeStore().list(for: owner))
    }

    func testRoundTrip() throws {
        let store = makeStore()
        let list = try sampleList().toggling("food-1-mass", at: t0).addingManual(name: "Pain", id: UUID(), at: t0)
        try store.save(list)
        XCTAssertEqual(try store.load(), list)
        XCTAssertEqual(store.list(for: owner), list)
    }

    func testOtherAccountDoesNotSeeTheList() throws {
        let store = makeStore()
        try store.save(sampleList())
        XCTAssertNil(store.list(for: UUID()))
    }

    func testDeleteRemovesFileAndIsIdempotent() throws {
        let store = makeStore()
        try store.save(sampleList())
        try store.delete()
        XCTAssertNil(try store.load())
        XCTAssertNoThrow(try store.delete())
    }

    func testUnreadableFileGivesNoList() throws {
        let store = makeStore()
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data("pas du json".utf8).write(to: store.fileURL)
        XCTAssertNil(store.list(for: owner))
    }
}
