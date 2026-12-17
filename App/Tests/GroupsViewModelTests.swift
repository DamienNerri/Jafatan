import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class GroupsViewModelTests: XCTestCase {

    private let owner = UUID()
    private let friend = UUID()

    private func makeViewModel(service: GroupService? = FakeGroupService()) -> GroupsViewModel {
        GroupsViewModel(ownerId: owner, service: service)
    }

    // MARK: - Chargement

    func testEmptyStateWithoutGroups() async {
        let viewModel = makeViewModel()
        await viewModel.load()
        XCTAssertTrue(viewModel.isEmpty)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertFalse(viewModel.isLoading)
        XCTAssertEqual(viewModel.sharing, .none, "par défaut, rien n'est partagé")
    }

    func testLoadShowsGroupsAndSharing() async {
        let service = FakeGroupService(
            groups: [GroupSummary(id: 1, name: "Les Jaffas")],
            sharing: SharingSettings(shareWeightTrend: true)
        )
        let viewModel = makeViewModel(service: service)
        await viewModel.load()
        XCTAssertEqual(viewModel.groups.map(\.name), ["Les Jaffas"])
        XCTAssertTrue(viewModel.sharing.shareWeightTrend)
        XCTAssertFalse(viewModel.sharing.shareWorkoutCount)
    }

    func testLoadOfflineShowsMessage() async {
        let service = FakeGroupService()
        service.isOffline = true
        let viewModel = makeViewModel(service: service)
        await viewModel.load()
        XCTAssertTrue(viewModel.isOffline)
        XCTAssertEqual(viewModel.errorMessage, GroupsViewModel.offlineMessage)
    }

    func testWithoutServiceNothingHappens() async {
        let viewModel = makeViewModel(service: nil)
        await viewModel.load()
        XCTAssertTrue(viewModel.isUnavailable)
        viewModel.newGroupName = "Club"
        viewModel.displayName = "Dam"
        let id = await viewModel.createGroup()
        XCTAssertNil(id)
    }

    // MARK: - Créer

    func testCreateGroupSendsTrimmedValuesAndShowsIt() async {
        let service = FakeGroupService()
        let viewModel = makeViewModel(service: service)
        viewModel.startCreate()
        viewModel.newGroupName = "  Les Jaffas "
        viewModel.displayName = " Dam "

        let id = await viewModel.createGroup()

        XCTAssertNotNil(id)
        XCTAssertEqual(service.createdGroups.first?.name, "Les Jaffas")
        XCTAssertEqual(service.createdGroups.first?.displayName, "Dam")
        XCTAssertEqual(viewModel.groups.map(\.name), ["Les Jaffas"])
        XCTAssertFalse(viewModel.isShowingCreate)
        XCTAssertNil(viewModel.formError)
    }

    func testCreateGroupRefusesEmailAsPseudo() async {
        let service = FakeGroupService()
        let viewModel = makeViewModel(service: service)
        viewModel.startCreate()
        viewModel.newGroupName = "Club"
        viewModel.displayName = "dam@exemple.fr"

        let id = await viewModel.createGroup()

        XCTAssertNil(id)
        XCTAssertTrue(service.createdGroups.isEmpty, "l'e-mail n'est jamais envoyé")
        XCTAssertEqual(viewModel.formError, GroupInputError.displayNameLooksLikeEmail.errorDescription)
        XCTAssertTrue(viewModel.isShowingCreate)
    }

    func testCreateGroupOffline() async {
        let service = FakeGroupService()
        service.isOffline = true
        let viewModel = makeViewModel(service: service)
        viewModel.startCreate()
        viewModel.newGroupName = "Club"
        viewModel.displayName = "Dam"

        let id = await viewModel.createGroup()

        XCTAssertNil(id)
        XCTAssertEqual(viewModel.formError, GroupServiceError.network.message)
        XCTAssertTrue(viewModel.isShowingCreate)
        XCTAssertFalse(viewModel.isSubmitting)
    }

    // MARK: - Rejoindre

    func testJoinWithValidCode() async {
        let service = FakeGroupService()
        service.codes["ABCD2345"] = 7
        let viewModel = makeViewModel(service: service)
        viewModel.startJoin()
        viewModel.joinCode = "abcd 2345"
        viewModel.displayName = "Béa"

        let id = await viewModel.joinGroup()

        XCTAssertEqual(id, 7)
        XCTAssertEqual(service.joinedCodes.first?.code, "ABCD2345", "code normalisé avant l'envoi")
        XCTAssertEqual(viewModel.groups.map(\.id), [7])
        XCTAssertFalse(viewModel.isShowingJoin)
        XCTAssertNil(viewModel.formError)
    }

    func testJoinWithUnknownOrExpiredCodeShowsFrenchMessage() async {
        let service = FakeGroupService()
        let viewModel = makeViewModel(service: service)
        viewModel.startJoin()
        viewModel.joinCode = "ZZZZZZZZ"
        viewModel.displayName = "Béa"

        let id = await viewModel.joinGroup()

        XCTAssertNil(id)
        XCTAssertEqual(viewModel.formError, "Code invalide ou expiré. Demande un nouveau code à ton ami.")
        XCTAssertTrue(viewModel.isShowingJoin)
    }

    func testJoinWithMalformedCodeIsRefusedWithoutCallingServer() async {
        let service = FakeGroupService()
        let viewModel = makeViewModel(service: service)
        viewModel.joinCode = "ABC0"
        viewModel.displayName = "Béa"

        let id = await viewModel.joinGroup()

        XCTAssertNil(id)
        XCTAssertTrue(service.joinedCodes.isEmpty)
        XCTAssertEqual(viewModel.formError, GroupInputError.invalidCode.errorDescription)
    }

    func testJoinOffline() async {
        let service = FakeGroupService()
        service.isOffline = true
        let viewModel = makeViewModel(service: service)
        viewModel.joinCode = "ABCD2345"
        viewModel.displayName = "Béa"

        let id = await viewModel.joinGroup()

        XCTAssertNil(id)
        XCTAssertEqual(viewModel.formError, GroupServiceError.network.message)
    }

    // MARK: - Détail, invitation, quitter

    func testMembersListMeFirstWithSharingSummary() async {
        let service = FakeGroupService(
            groups: [GroupSummary(id: 1, name: "Les Jaffas")],
            membersByGroup: [1: [
                GroupMember(userId: friend, displayName: "Béa", shareWorkoutCount: true),
                GroupMember(userId: owner, displayName: "Dam"),
            ]]
        )
        let viewModel = makeViewModel(service: service)
        await viewModel.load()
        await viewModel.loadMembers(groupId: 1)

        let members = viewModel.members(of: 1)
        XCTAssertEqual(members.map(\.displayName), ["Dam", "Béa"])
        XCTAssertTrue(viewModel.isMe(members[0]))
        XCTAssertEqual(members[1].sharingSummary, "Partage : séances de la semaine")
    }

    func testMakeInviteShowsCode() async {
        let service = FakeGroupService(groups: [GroupSummary(id: 1, name: "Les Jaffas")])
        let viewModel = makeViewModel(service: service)
        await viewModel.load()
        await viewModel.makeInvite(groupId: 1)
        XCTAssertEqual(viewModel.inviteCodes[1], "ABCD2345")
        XCTAssertTrue(GroupsViewModel.inviteMessage(code: "ABCD2345", groupName: "Les Jaffas").contains("ABCD2345"))
    }

    func testLeaveRemovesGroup() async {
        let service = FakeGroupService(groups: [GroupSummary(id: 1, name: "Les Jaffas"), GroupSummary(id: 2, name: "Club")])
        let viewModel = makeViewModel(service: service)
        await viewModel.load()

        let left = await viewModel.leave(groupId: 1)

        XCTAssertTrue(left)
        XCTAssertEqual(service.leftGroups, [1])
        XCTAssertEqual(viewModel.groups.map(\.id), [2])
    }

    func testLeaveOfflineKeepsGroup() async {
        let service = FakeGroupService(groups: [GroupSummary(id: 1, name: "Les Jaffas")])
        let viewModel = makeViewModel(service: service)
        await viewModel.load()
        service.isOffline = true

        let left = await viewModel.leave(groupId: 1)

        XCTAssertFalse(left)
        XCTAssertEqual(viewModel.groups.map(\.id), [1])
        XCTAssertEqual(viewModel.detailError, GroupServiceError.network.message)
    }

    // MARK: - Réglages de partage

    func testToggleSharingWritesImmediately() async {
        let service = FakeGroupService()
        let viewModel = makeViewModel(service: service)
        await viewModel.load()

        await viewModel.setShareWeightTrend(true)

        XCTAssertEqual(service.savedSharing, [SharingSettings(shareWeightTrend: true)])
        XCTAssertTrue(viewModel.sharing.shareWeightTrend)
        XCTAssertNil(viewModel.sharingError)
        XCTAssertFalse(viewModel.isSavingSharing)
    }

    func testDisablingSharingFailsThenRestoresServerState() async {
        let service = FakeGroupService(sharing: SharingSettings(shareWeightTrend: true, shareWorkoutCount: true))
        let viewModel = makeViewModel(service: service)
        await viewModel.load()
        service.saveSharingError = .unknown

        await viewModel.setShareWorkoutCount(false)

        XCTAssertEqual(viewModel.sharing, SharingSettings(shareWeightTrend: true, shareWorkoutCount: true),
                       "l'interrupteur revient à l'état du serveur")
        XCTAssertEqual(viewModel.sharingError, GroupsViewModel.sharingErrorMessage)
    }

    func testEnablingSharingOfflineNeverShowsSharedByMistake() async {
        let service = FakeGroupService()
        let viewModel = makeViewModel(service: service)
        await viewModel.load()
        service.isOffline = true

        await viewModel.setShareWeightTrend(true)

        XCTAssertFalse(viewModel.sharing.shareWeightTrend, "sans réseau, rien n'est affiché comme partagé")
        XCTAssertEqual(viewModel.sharingError, GroupsViewModel.sharingErrorMessage)
        XCTAssertTrue(service.savedSharing.isEmpty)
    }

    func testSuccessfulToggleClearsPreviousError() async {
        let service = FakeGroupService()
        let viewModel = makeViewModel(service: service)
        await viewModel.load()
        service.isOffline = true
        await viewModel.setShareWorkoutCount(true)
        service.isOffline = false

        await viewModel.setShareWorkoutCount(true)

        XCTAssertTrue(viewModel.sharing.shareWorkoutCount)
        XCTAssertNil(viewModel.sharingError)
    }
}
