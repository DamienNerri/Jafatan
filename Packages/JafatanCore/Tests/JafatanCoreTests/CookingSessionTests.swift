import XCTest
@testable import JafatanCore

final class CookingSessionTests: XCTestCase {

    // MARK: - Navigation

    func testStartsOnFirstStep() {
        let session = CookingSession(stepCount: 5)
        XCTAssertEqual(session.index, 0)
        XCTAssertTrue(session.isFirst)
        XCTAssertFalse(session.isLast)
        XCTAssertFalse(session.isEmpty)
        XCTAssertEqual(session.progressText, "Étape 1 sur 5")
    }

    func testPreviousOnFirstStepDoesNothing() {
        var session = CookingSession(stepCount: 3)
        session.previous()
        XCTAssertEqual(session.index, 0)
        XCTAssertTrue(session.isFirst)
    }

    func testNextOnLastStepDoesNothing() {
        var session = CookingSession(stepCount: 3)
        session.next()
        session.next()
        XCTAssertEqual(session.index, 2)
        XCTAssertTrue(session.isLast)
        XCTAssertEqual(session.progressText, "Étape 3 sur 3")
        session.next()
        XCTAssertEqual(session.index, 2)
        XCTAssertTrue(session.isLast)
    }

    func testForwardAndBack() {
        var session = CookingSession(stepCount: 4)
        session.next()
        session.next()
        XCTAssertEqual(session.progressText, "Étape 3 sur 4")
        XCTAssertFalse(session.isFirst)
        XCTAssertFalse(session.isLast)
        session.previous()
        XCTAssertEqual(session.index, 1)
        XCTAssertEqual(session.progressText, "Étape 2 sur 4")
    }

    func testSingleStepIsFirstAndLast() {
        var session = CookingSession(stepCount: 1)
        XCTAssertTrue(session.isFirst)
        XCTAssertTrue(session.isLast)
        session.next()
        session.previous()
        XCTAssertEqual(session.index, 0)
        XCTAssertEqual(session.progressText, "Étape 1 sur 1")
    }

    func testNoStepIsEmpty() {
        var session = CookingSession(stepCount: 0)
        XCTAssertTrue(session.isEmpty)
        XCTAssertTrue(session.isFirst)
        XCTAssertTrue(session.isLast)
        session.next()
        session.go(to: 3)
        XCTAssertEqual(session.index, 0)
        XCTAssertEqual(session.progressText, "Aucune étape")
    }

    func testNegativeStepCountIsEmpty() {
        XCTAssertTrue(CookingSession(stepCount: -2).isEmpty)
    }

    func testGoToIsClamped() {
        var session = CookingSession(stepCount: 5)
        session.go(to: 3)
        XCTAssertEqual(session.index, 3)
        session.go(to: 12)
        XCTAssertEqual(session.index, 4)
        session.go(to: -1)
        XCTAssertEqual(session.index, 0)
        XCTAssertEqual(CookingSession(stepCount: 2, index: 9).index, 1)
    }

    // MARK: - Ingrédients de l'étape

    func testMatchesFirstWordBeforeComma() {
        let ingredients = ["Riz blanc, cuit", "Courgette, crue", "Huile d'olive"]
        XCTAssertEqual(StepIngredients.ingredientsMentioned(in: "Cuire le riz 10 minutes.", ingredients: ingredients), [0])
        XCTAssertEqual(StepIngredients.ingredientsMentioned(in: "Arroser d'un filet d'huile.", ingredients: ingredients), [2])
    }

    func testIgnoresCaseAndAccents() {
        XCTAssertEqual(StepIngredients.ingredientsMentioned(in: "Casser l'œuf dans un bol.", ingredients: ["Œufs, entiers"]), [0])
        XCTAssertEqual(StepIngredients.ingredientsMentioned(in: "Battre les OEUFS.", ingredients: ["Œuf, cru"]), [0])
        XCTAssertEqual(StepIngredients.ingredientsMentioned(in: "Égoutter les pates.", ingredients: ["Pâtes alimentaires, cuites"]), [0])
        XCTAssertEqual(StepIngredients.ingredientsMentioned(in: "Ajouter la crème.", ingredients: ["CREME fraiche"]), [0])
    }

    func testToleratesPlural() {
        let ingredients = ["Courgette, crue", "Poireau"]
        XCTAssertEqual(StepIngredients.ingredientsMentioned(in: "Couper les courgettes et les poireaux.", ingredients: ingredients), [0, 1])
        XCTAssertEqual(StepIngredients.ingredientsMentioned(in: "Couper la tomate.", ingredients: ["Tomates"]), [0])
    }

    func testNoMentionGivesEmptyList() {
        XCTAssertEqual(StepIngredients.ingredientsMentioned(in: "Préchauffer le four à 180 °C.", ingredients: ["Riz", "Thon"]), [])
        XCTAssertEqual(StepIngredients.ingredientsMentioned(in: "", ingredients: ["Riz"]), [])
    }

    func testMatchesWholeWordsOnly() {
        XCTAssertEqual(StepIngredients.ingredientsMentioned(in: "Laver la laitue.", ingredients: ["Lait demi-écrémé"]), [])
    }

    func testEmptyOrStopWordNameIsIgnored() {
        XCTAssertEqual(StepIngredients.ingredientsMentioned(in: "Mélanger de la sauce.", ingredients: ["", "   ", ", cuit", "de"]), [])
    }

    func testSkipsLeadingStopWord() {
        XCTAssertEqual(StepIngredients.keyword(of: "Le riz, cuit"), "riz")
        XCTAssertEqual(StepIngredients.keyword(of: "Riz blanc, cuit"), "riz")
        XCTAssertNil(StepIngredients.keyword(of: ""))
    }
}
