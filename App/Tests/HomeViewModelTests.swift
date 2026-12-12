import XCTest
@testable import Jafatan

@MainActor
final class HomeViewModelTests: XCTestCase {

    func testCaloriesTextIsPlaceholderBeforeLoading() {
        let viewModel = HomeViewModel()
        XCTAssertEqual(viewModel.caloriesText, "–")
    }

    func testLoadExampleComputesTargets() {
        let viewModel = HomeViewModel()
        viewModel.loadExample()
        XCTAssertNotNil(viewModel.targets)
        XCTAssertTrue(viewModel.caloriesText.hasSuffix(" kcal"))
    }
}
