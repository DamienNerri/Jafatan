import XCTest
@testable import JafatanCore

final class NumberInputTests: XCTestCase {

    func testDecimalAcceptsCommaAndDot() {
        XCTAssertEqual(NumberInput.decimal("72,5"), 72.5)
        XCTAssertEqual(NumberInput.decimal("72.5"), 72.5)
        XCTAssertEqual(NumberInput.decimal(" 80 "), 80)
        XCTAssertEqual(NumberInput.decimal("1\u{00A0}80"), 180)
    }

    func testDecimalRejectsGarbage() {
        XCTAssertNil(NumberInput.decimal(""))
        XCTAssertNil(NumberInput.decimal("   "))
        XCTAssertNil(NumberInput.decimal("abc"))
        XCTAssertNil(NumberInput.decimal("7,2,5"))
        XCTAssertNil(NumberInput.decimal("nan"))
        XCTAssertNil(NumberInput.decimal("inf"))
    }

    func testIntegerParsing() {
        XCTAssertEqual(NumberInput.integer("30"), 30)
        XCTAssertEqual(NumberInput.integer(" 42 "), 42)
        XCTAssertNil(NumberInput.integer("30,5"))
        XCTAssertNil(NumberInput.integer(""))
        XCTAssertNil(NumberInput.integer("trente"))
    }

    func testFormat() {
        XCTAssertEqual(NumberInput.format(80), "80")
        XCTAssertEqual(NumberInput.format(72.5), "72,5")
    }

    func testFormatThenParseRoundTrips() {
        for value in [55.0, 72.5, 101.3, 180.0] {
            XCTAssertEqual(NumberInput.decimal(NumberInput.format(value))!, value, accuracy: 0.001)
        }
    }
}
