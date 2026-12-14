import XCTest
import JafatanCore
@testable import Jafatan

/// Les niveaux d'activité sont globaux, sport compris (décision JAF-13) : chaque détail le dit.
final class ProfileLabelsTests: XCTestCase {

    func testEachActivityLevelHasNonEmptyDetail() {
        for level in ActivityLevel.allCases {
            XCTAssertFalse(level.detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(level)")
        }
    }

    func testEachActivityLevelDetailMentionsSport() {
        for level in ActivityLevel.allCases {
            XCTAssertTrue(level.detail.lowercased().contains("sport"), "\(level) : \(level.detail)")
        }
    }

    func testActivityLevelLabelsAndDetailsAreDistinct() {
        let labels = ActivityLevel.allCases.map(\.label)
        let details = ActivityLevel.allCases.map(\.detail)
        XCTAssertEqual(Set(labels).count, labels.count)
        XCTAssertEqual(Set(details).count, details.count)
    }
}
