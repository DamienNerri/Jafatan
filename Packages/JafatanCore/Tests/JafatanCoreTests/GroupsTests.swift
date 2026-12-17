import XCTest
@testable import JafatanCore

final class GroupsTests: XCTestCase {

    // MARK: - Nom du groupe

    func testGroupNameIsTrimmed() throws {
        XCTAssertEqual(try GroupInput.groupName("  Les Jaffas \n"), "Les Jaffas")
    }

    func testEmptyGroupNameIsRejected() {
        XCTAssertThrowsError(try GroupInput.groupName("   ")) { error in
            XCTAssertEqual(error as? GroupInputError, .groupNameEmpty)
        }
    }

    func testGroupNameLengthBounds() throws {
        XCTAssertEqual(try GroupInput.groupName(String(repeating: "a", count: 40)).count, 40)
        XCTAssertThrowsError(try GroupInput.groupName(String(repeating: "a", count: 41))) { error in
            XCTAssertEqual(error as? GroupInputError, .groupNameTooLong)
        }
    }

    // MARK: - Pseudo

    func testDisplayNameIsTrimmed() throws {
        XCTAssertEqual(try GroupInput.displayName("  Dam  "), "Dam")
    }

    func testEmptyDisplayNameIsRejected() {
        XCTAssertThrowsError(try GroupInput.displayName("  ")) { error in
            XCTAssertEqual(error as? GroupInputError, .displayNameTooShort)
        }
    }

    func testOneCharacterDisplayNameIsRejected() {
        XCTAssertThrowsError(try GroupInput.displayName("D")) { error in
            XCTAssertEqual(error as? GroupInputError, .displayNameTooShort)
        }
    }

    func testDisplayNameLengthBounds() throws {
        XCTAssertEqual(try GroupInput.displayName("Al"), "Al")
        XCTAssertEqual(try GroupInput.displayName(String(repeating: "b", count: 30)).count, 30)
        XCTAssertThrowsError(try GroupInput.displayName(String(repeating: "b", count: 31))) { error in
            XCTAssertEqual(error as? GroupInputError, .displayNameTooLong)
        }
    }

    func testDisplayNameLengthCountsUnicodeScalarsLikePostgres() {
        // 16 drapeaux = 16 caractères affichés mais 32 points de code : refusé comme par char_length.
        let flags = String(repeating: "🇫🇷", count: 16)
        XCTAssertThrowsError(try GroupInput.displayName(flags)) { error in
            XCTAssertEqual(error as? GroupInputError, .displayNameTooLong)
        }
    }

    func testEmailAsDisplayNameIsRejected() {
        XCTAssertThrowsError(try GroupInput.displayName("dam@exemple.fr")) { error in
            XCTAssertEqual(error as? GroupInputError, .displayNameLooksLikeEmail)
        }
        XCTAssertThrowsError(try GroupInput.displayName("Dam @ home"))
    }

    // MARK: - Code d'invitation

    func testCodeIsNormalized() throws {
        XCTAssertEqual(try GroupInput.inviteCode(" abcd efgh "), "ABCDEFGH")
        XCTAssertEqual(try GroupInput.inviteCode("abcd-2345"), "ABCD2345")
    }

    func testCodeWithAmbiguousCharacterIsRejected() {
        for code in ["ABCDEFGO", "ABCDEFG0", "ABCDEFG1", "ABCDEFGI"] {
            XCTAssertThrowsError(try GroupInput.inviteCode(code), code) { error in
                XCTAssertEqual(error as? GroupInputError, .invalidCode)
            }
        }
    }

    func testCodeWithWrongLengthIsRejected() {
        XCTAssertThrowsError(try GroupInput.inviteCode("ABCDEFG"))
        XCTAssertThrowsError(try GroupInput.inviteCode("ABCDEFGHJ"))
        XCTAssertThrowsError(try GroupInput.inviteCode(""))
    }

    func testAlphabetHasThirtyTwoSymbolsWithoutAmbiguousOnes() {
        XCTAssertEqual(Set(GroupInput.codeAlphabet).count, 32)
        for ambiguous in ["0", "O", "1", "I"] {
            XCTAssertFalse(GroupInput.codeAlphabet.contains(ambiguous))
        }
    }

    func testErrorMessagesAreInFrench() {
        XCTAssertEqual(GroupInputError.displayNameLooksLikeEmail.errorDescription,
                       "Choisis un pseudo, pas ton e-mail : il sera visible de tes amis.")
        XCTAssertEqual(GroupInputError.invalidCode.errorDescription,
                       "Le code fait 8 caractères, lettres et chiffres. Vérifie-le.")
    }

    // MARK: - Modèles

    func testSharingSettingsDefaultToNothingShared() {
        XCTAssertEqual(SharingSettings(), SharingSettings(shareWeightTrend: false, shareWorkoutCount: false))
        XCTAssertEqual(SharingSettings.none, SharingSettings())
    }

    func testSharingSettingsCodingUsesSnakeCase() throws {
        let data = try JSONEncoder().encode(SharingSettings(shareWeightTrend: true))
        let object = try JSONDecoder().decode([String: Bool].self, from: data)
        XCTAssertEqual(object, ["share_weight_trend": true, "share_workout_count": false])
    }

    func testGroupMemberDecodesFunctionRow() throws {
        let json = """
        [{"user_id":"11111111-1111-1111-1111-111111111111","display_name":"Dam",
          "share_weight_trend":true,"share_workout_count":false}]
        """
        let members = try JSONDecoder().decode([GroupMember].self, from: Data(json.utf8))
        XCTAssertEqual(members, [GroupMember(
            userId: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            displayName: "Dam",
            shareWeightTrend: true
        )])
    }

    func testGroupSummaryDecodesTableRow() throws {
        let groups = try JSONDecoder().decode([GroupSummary].self, from: Data(#"[{"id":7,"name":"Les Jaffas"}]"#.utf8))
        XCTAssertEqual(groups, [GroupSummary(id: 7, name: "Les Jaffas")])
    }

    func testSharingSummary() {
        let id = UUID()
        XCTAssertEqual(GroupMember(userId: id, displayName: "Al").sharingSummary, "Ne partage rien pour l'instant")
        XCTAssertEqual(GroupMember(userId: id, displayName: "Al", shareWeightTrend: true).sharingSummary,
                       "Partage : tendance du poids")
        XCTAssertEqual(GroupMember(userId: id, displayName: "Al", shareWeightTrend: true, shareWorkoutCount: true).sharingSummary,
                       "Partage : tendance du poids et séances de la semaine")
    }
}
