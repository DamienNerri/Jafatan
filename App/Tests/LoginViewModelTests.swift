import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class LoginViewModelTests: XCTestCase {

    private var auth: FakeAuthService!
    private var signedInUsers: [AuthUser] = []

    override func setUp() async throws {
        auth = FakeAuthService()
        signedInUsers = []
    }

    private func makeViewModel() -> LoginViewModel {
        LoginViewModel(auth: auth) { [weak self] user in
            self?.signedInUsers.append(user)
        }
    }

    // MARK: - E-mail

    func testStartsOnEmailStep() {
        let viewModel = makeViewModel()
        XCTAssertEqual(viewModel.step, .email)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertFalse(viewModel.isLoading)
    }

    func testInvalidEmailsAreRejectedWithoutNetworkCall() async {
        let viewModel = makeViewModel()
        for email in ["", "   ", "abc", "abc@exemple"] {
            viewModel.email = email
            await viewModel.sendCode()
            XCTAssertEqual(viewModel.step, .email, email)
            XCTAssertNotNil(viewModel.errorMessage, email)
        }
        XCTAssertTrue(auth.sentEmails.isEmpty)
    }

    func testEmptyEmailShowsClearMessage() async {
        let viewModel = makeViewModel()
        await viewModel.sendCode()
        XCTAssertEqual(viewModel.errorMessage, LoginInputError.emptyEmail.message)
    }

    func testValidEmailSendsCodeAndGoesToCodeStep() async {
        let viewModel = makeViewModel()
        viewModel.email = "  Damien@Exemple.fr "
        await viewModel.sendCode()
        XCTAssertEqual(auth.sentEmails, ["damien@exemple.fr"])
        XCTAssertEqual(viewModel.step, .code)
        XCTAssertEqual(viewModel.sentEmail, "damien@exemple.fr")
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertNotNil(viewModel.infoMessage)
        XCTAssertFalse(viewModel.isLoading)
    }

    func testNoNetworkWhenSendingShowsMessageAndStaysUsable() async {
        auth.sendCodeError = .network
        let viewModel = makeViewModel()
        viewModel.email = "damien@exemple.fr"
        await viewModel.sendCode()
        XCTAssertEqual(viewModel.step, .email)
        XCTAssertEqual(viewModel.errorMessage, AuthServiceError.network.message)
        XCTAssertFalse(viewModel.isLoading)

        auth.sendCodeError = nil
        await viewModel.sendCode()
        XCTAssertEqual(viewModel.step, .code)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testRateLimitShowsMessage() async {
        auth.sendCodeError = .rateLimited
        let viewModel = makeViewModel()
        viewModel.email = "damien@exemple.fr"
        await viewModel.sendCode()
        XCTAssertEqual(viewModel.errorMessage, AuthServiceError.rateLimited.message)
    }

    // MARK: - Code

    private func viewModelOnCodeStep() async -> LoginViewModel {
        let viewModel = makeViewModel()
        viewModel.email = "damien@exemple.fr"
        await viewModel.sendCode()
        return viewModel
    }

    func testMalformedCodeIsRejectedLocally() async {
        let viewModel = await viewModelOnCodeStep()
        for code in ["12345", "abcdef", "1234567", ""] {
            viewModel.code = code
            await viewModel.verifyCode()
            XCTAssertEqual(viewModel.errorMessage, LoginInputError.invalidCode.message, code)
        }
        XCTAssertTrue(auth.verifyCalls.isEmpty)
        XCTAssertTrue(signedInUsers.isEmpty)
    }

    func testWrongCodeShowsMessage() async {
        let viewModel = await viewModelOnCodeStep()
        viewModel.code = "654321"
        await viewModel.verifyCode()
        XCTAssertEqual(viewModel.errorMessage, AuthServiceError.invalidCode.message)
        XCTAssertEqual(viewModel.step, .code)
        XCTAssertTrue(signedInUsers.isEmpty)
        XCTAssertFalse(viewModel.isLoading)
    }

    func testNoNetworkWhenVerifyingShowsMessage() async {
        auth.verifyError = .network
        let viewModel = await viewModelOnCodeStep()
        viewModel.code = "123456"
        await viewModel.verifyCode()
        XCTAssertEqual(viewModel.errorMessage, AuthServiceError.network.message)
        XCTAssertTrue(signedInUsers.isEmpty)
        XCTAssertFalse(viewModel.isLoading)
    }

    func testRightCodeSignsIn() async {
        let viewModel = await viewModelOnCodeStep()
        viewModel.code = " 123 456 "
        await viewModel.verifyCode()
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(auth.verifyCalls.first?.email, "damien@exemple.fr")
        XCTAssertEqual(auth.verifyCalls.first?.code, "123456")
        XCTAssertEqual(signedInUsers, [auth.userOnVerify])
    }

    func testResendCodeSendsAgainToSameEmail() async {
        let viewModel = await viewModelOnCodeStep()
        viewModel.code = "111"
        await viewModel.resendCode()
        XCTAssertEqual(auth.sentEmails, ["damien@exemple.fr", "damien@exemple.fr"])
        XCTAssertEqual(viewModel.code, "")
        XCTAssertEqual(viewModel.step, .code)
    }

    func testChangeEmailGoesBackToEmailStep() async {
        let viewModel = await viewModelOnCodeStep()
        viewModel.changeEmail()
        XCTAssertEqual(viewModel.step, .email)
        XCTAssertNil(viewModel.sentEmail)
        XCTAssertNil(viewModel.errorMessage)
    }
}

final class AppConfigTests: XCTestCase {

    func testMissingValuesGiveNoConfig() {
        XCTAssertNil(AppConfig(url: nil, anonKey: nil))
        XCTAssertNil(AppConfig(url: "", anonKey: ""))
        XCTAssertNil(AppConfig(url: "https://exemple.test", anonKey: "  "))
        XCTAssertNil(AppConfig(url: "  ", anonKey: "cle"))
    }

    func testInvalidURLGivesNoConfig() {
        XCTAssertNil(AppConfig(url: "pas une url", anonKey: "cle"))
        XCTAssertNil(AppConfig(url: "ftp://exemple.test", anonKey: "cle"))
        XCTAssertNil(AppConfig(url: "https://", anonKey: "cle"))
    }

    func testValidValuesGiveConfig() {
        let config = AppConfig(url: " https://exemple.test ", anonKey: "cle")
        XCTAssertEqual(config?.supabaseURL.absoluteString, "https://exemple.test")
        XCTAssertEqual(config?.supabaseAnonKey, "cle")
    }
}
