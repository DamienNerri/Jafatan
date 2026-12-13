import XCTest
@testable import JafatanCore

final class LoginInputTests: XCTestCase {

    // MARK: - E-mail

    func testEmailIsTrimmedAndLowercased() throws {
        XCTAssertEqual(try LoginInput.normalizedEmail("  Damien@Exemple.FR \n"), "damien@exemple.fr")
        XCTAssertEqual(try LoginInput.normalizedEmail("prenom.nom+jafatan@mail.co.uk"), "prenom.nom+jafatan@mail.co.uk")
    }

    func testEmptyEmailIsRejected() {
        XCTAssertThrowsError(try LoginInput.normalizedEmail("")) { error in
            XCTAssertEqual(error as? LoginInputError, .emptyEmail)
        }
        XCTAssertThrowsError(try LoginInput.normalizedEmail("   ")) { error in
            XCTAssertEqual(error as? LoginInputError, .emptyEmail)
        }
    }

    func testMalformedEmailsAreRejected() {
        let invalid = [
            "abc",
            "abc@",
            "@exemple.fr",
            "abc@exemple",
            "abc@exemple.",
            "abc@.fr",
            "abc@exemple..fr",
            "abc@exemple.f",
            "a@b@exemple.fr",
            "pre nom@exemple.fr",
            "abc@exe mple.fr"
        ]
        for email in invalid {
            XCTAssertThrowsError(try LoginInput.normalizedEmail(email), email) { error in
                XCTAssertEqual(error as? LoginInputError, .invalidEmail, email)
            }
        }
    }

    func testTooLongEmailIsRejected() {
        let local = String(repeating: "a", count: 250)
        XCTAssertThrowsError(try LoginInput.normalizedEmail("\(local)@exemple.fr")) { error in
            XCTAssertEqual(error as? LoginInputError, .invalidEmail)
        }
    }

    // MARK: - Code

    func testSixDigitCodeIsAccepted() throws {
        XCTAssertEqual(try LoginInput.normalizedCode("123456"), "123456")
        XCTAssertEqual(try LoginInput.normalizedCode(" 123 456 "), "123456")
        XCTAssertEqual(try LoginInput.normalizedCode("000000"), "000000")
    }

    func testInvalidCodesAreRejected() {
        let invalid = ["", "12345", "1234567", "12345a", "abcdef", "12-456", "١٢٣٤٥٦"]
        for code in invalid {
            XCTAssertThrowsError(try LoginInput.normalizedCode(code), code) { error in
                XCTAssertEqual(error as? LoginInputError, .invalidCode, code)
            }
        }
    }

    func testMessagesAreInFrench() {
        XCTAssertTrue(LoginInputError.emptyEmail.message.contains("e-mail"))
        XCTAssertTrue(LoginInputError.invalidEmail.message.contains("pas valide"))
        XCTAssertTrue(LoginInputError.invalidCode.message.contains("6 chiffres"))
    }
}
