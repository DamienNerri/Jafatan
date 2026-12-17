import Foundation
import JafatanCore

/// État des écrans « Groupe » et « Partage » (JAF-29) : mes groupes, créer, rejoindre avec un code,
/// membres (pseudos et ce qu'ils partagent), code d'invitation, quitter, réglages de partage.
///
/// - Par défaut rien n'est partagé (décision JAF-14). Un interrupteur écrit tout de suite sur le
///   serveur ; en cas d'échec il revient à l'état du serveur avec un message, pour ne jamais
///   afficher « partagé » à tort.
/// - Le pseudo est validé dans JafatanCore : ni vide, ni e-mail. L'e-mail n'est jamais envoyé.
@MainActor
final class GroupsViewModel: ObservableObject {
    static let loadErrorMessage = "Impossible de récupérer tes groupes pour l'instant. Réessaie dans un moment."
    static let offlineMessage = "Hors ligne : tes groupes s'afficheront dès que le réseau revient."
    static let emptyMessage = "Pas encore de groupe : crée le tien ou rejoins tes amis avec leur code. On avance mieux à plusieurs !"
    static let sharingErrorMessage = "Ton réglage n'a pas pu être enregistré : rien n'a changé. Réessaie quand tu as du réseau."

    @Published private(set) var groups: [GroupSummary] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isOffline = false
    @Published private(set) var errorMessage: String?

    // Formulaires « Créer » et « Rejoindre ».
    @Published var isShowingCreate = false
    @Published var isShowingJoin = false
    @Published var newGroupName = ""
    @Published var joinCode = ""
    @Published var displayName = ""
    @Published private(set) var formError: String?
    @Published private(set) var isSubmitting = false

    // Détail d'un groupe.
    @Published private(set) var membersByGroup: [Int64: [GroupMember]] = [:]
    @Published private(set) var inviteCodes: [Int64: String] = [:]
    @Published private(set) var detailError: String?

    // Réglages de partage : toujours l'état connu du serveur (ou la valeur en cours d'envoi).
    @Published private(set) var sharing: SharingSettings = .none
    @Published private(set) var isSavingSharing = false
    @Published private(set) var sharingError: String?

    let ownerId: UUID
    private let service: GroupService?

    init(ownerId: UUID, service: GroupService?) {
        self.ownerId = ownerId
        self.service = service
    }

    var isEmpty: Bool { groups.isEmpty }

    /// `true` quand le serveur n'est pas configuré : l'écran l'explique au lieu d'échouer.
    var isUnavailable: Bool { service == nil }

    // MARK: - Chargement

    /// Mes groupes et mes réglages de partage.
    func load() async {
        guard let service else { return }
        if groups.isEmpty { isLoading = true }
        defer { isLoading = false }
        do {
            groups = try await service.myGroups()
            isOffline = false
            errorMessage = nil
        } catch {
            let serviceError = Self.serviceError(error)
            isOffline = serviceError == .network
            errorMessage = isOffline ? Self.offlineMessage : Self.loadErrorMessage
            return
        }
        await loadSharing()
    }

    /// Relit les réglages de partage du serveur.
    func loadSharing() async {
        guard let service else { return }
        do {
            sharing = try await service.sharingSettings()
            sharingError = nil
        } catch {
            // On garde la dernière valeur connue ; « rien n'est partagé » par défaut.
        }
    }

    // MARK: - Créer, rejoindre

    func startCreate() {
        newGroupName = ""
        formError = nil
        isShowingCreate = true
    }

    func startJoin() {
        joinCode = ""
        formError = nil
        isShowingJoin = true
    }

    /// Crée le groupe saisi. Renvoie l'identifiant du groupe créé, ou `nil` (message dans `formError`).
    @discardableResult
    func createGroup() async -> Int64? {
        guard let service, !isSubmitting else { return nil }
        let name: String
        let pseudo: String
        do {
            name = try GroupInput.groupName(newGroupName)
            pseudo = try GroupInput.displayName(displayName)
        } catch {
            formError = Self.inputMessage(error)
            return nil
        }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let id = try await service.createGroup(name: name, displayName: pseudo)
            formError = nil
            isShowingCreate = false
            newGroupName = ""
            await reloadGroups()
            return id
        } catch {
            formError = Self.serviceError(error).message
            return nil
        }
    }

    /// Rejoint le groupe du code saisi. Renvoie l'identifiant du groupe, ou `nil` (message dans `formError`).
    @discardableResult
    func joinGroup() async -> Int64? {
        guard let service, !isSubmitting else { return nil }
        let code: String
        let pseudo: String
        do {
            code = try GroupInput.inviteCode(joinCode)
            pseudo = try GroupInput.displayName(displayName)
        } catch {
            formError = Self.inputMessage(error)
            return nil
        }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let id = try await service.joinGroup(code: code, displayName: pseudo)
            formError = nil
            isShowingJoin = false
            joinCode = ""
            await reloadGroups()
            return id
        } catch {
            formError = Self.serviceError(error).message
            return nil
        }
    }

    // MARK: - Détail d'un groupe

    func group(_ id: Int64) -> GroupSummary? {
        groups.first { $0.id == id }
    }

    /// Membres du groupe, l'utilisateur en premier.
    func members(of groupId: Int64) -> [GroupMember] {
        let list = membersByGroup[groupId] ?? []
        return list.filter { $0.userId == ownerId } + list.filter { $0.userId != ownerId }
    }

    func isMe(_ member: GroupMember) -> Bool { member.userId == ownerId }

    func loadMembers(groupId: Int64) async {
        guard let service else { return }
        do {
            membersByGroup[groupId] = try await service.members(groupId: groupId)
            detailError = nil
        } catch {
            detailError = Self.serviceError(error).message
        }
    }

    /// Crée un code d'invitation à partager.
    func makeInvite(groupId: Int64) async {
        guard let service else { return }
        do {
            inviteCodes[groupId] = try await service.createInvite(groupId: groupId)
            detailError = nil
        } catch {
            detailError = Self.serviceError(error).message
        }
    }

    /// Texte partagé avec le code (aucune donnée personnelle).
    static func inviteMessage(code: String, groupName: String) -> String {
        "Rejoins mon groupe « \(groupName) » sur Jafatan avec le code \(code) (valable 7 jours). On se motive ensemble !"
    }

    /// Quitte le groupe. Renvoie `true` si c'est fait.
    @discardableResult
    func leave(groupId: Int64) async -> Bool {
        guard let service else { return false }
        do {
            try await service.leaveGroup(groupId: groupId)
        } catch {
            detailError = Self.serviceError(error).message
            return false
        }
        detailError = nil
        groups.removeAll { $0.id == groupId }
        membersByGroup[groupId] = nil
        inviteCodes[groupId] = nil
        return true
    }

    func dismissDetailError() {
        detailError = nil
    }

    // MARK: - Réglages de partage

    func setShareWeightTrend(_ isOn: Bool) async {
        var updated = sharing
        updated.shareWeightTrend = isOn
        await saveSharing(updated)
    }

    func setShareWorkoutCount(_ isOn: Bool) async {
        var updated = sharing
        updated.shareWorkoutCount = isOn
        await saveSharing(updated)
    }

    /// Écrit tout de suite ; en cas d'échec, revient à l'état du serveur (relu, ou dernier connu).
    private func saveSharing(_ updated: SharingSettings) async {
        guard let service, updated != sharing else { return }
        let previous = sharing
        sharing = updated
        isSavingSharing = true
        defer { isSavingSharing = false }
        do {
            try await service.saveSharingSettings(updated)
            sharingError = nil
        } catch {
            sharing = (try? await service.sharingSettings()) ?? previous
            sharingError = Self.sharingErrorMessage
        }
    }

    // MARK: - Aides

    private func reloadGroups() async {
        guard let service else { return }
        if let fresh = try? await service.myGroups() {
            groups = fresh
            isOffline = false
            errorMessage = nil
        }
    }

    private static func serviceError(_ error: Error) -> GroupServiceError {
        error as? GroupServiceError ?? .unknown
    }

    private static func inputMessage(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? GroupServiceError.unknown.message
    }
}
