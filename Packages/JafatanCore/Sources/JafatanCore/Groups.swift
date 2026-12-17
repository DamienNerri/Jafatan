import Foundation

/// Erreurs de saisie des groupes d'amis (messages en français, tutoiement).
public enum GroupInputError: Error, Equatable, LocalizedError {
    /// Nom de groupe vide (après retrait des espaces).
    case groupNameEmpty
    /// Nom de groupe trop long.
    case groupNameTooLong
    /// Pseudo de moins de 2 caractères.
    case displayNameTooShort
    /// Pseudo de plus de 30 caractères.
    case displayNameTooLong
    /// Pseudo qui ressemble à un e-mail : l'e-mail ne doit jamais être visible des autres.
    case displayNameLooksLikeEmail
    /// Code d'invitation mal formé (longueur ou caractère hors alphabet).
    case invalidCode

    public var errorDescription: String? {
        switch self {
        case .groupNameEmpty:
            return "Donne un nom à ton groupe."
        case .groupNameTooLong:
            return "Le nom du groupe fait \(GroupInput.groupNameMaxLength) caractères au plus."
        case .displayNameTooShort:
            return "Ton pseudo fait au moins \(GroupInput.displayNameLength.lowerBound) caractères."
        case .displayNameTooLong:
            return "Ton pseudo fait \(GroupInput.displayNameLength.upperBound) caractères au plus."
        case .displayNameLooksLikeEmail:
            return "Choisis un pseudo, pas ton e-mail : il sera visible de tes amis."
        case .invalidCode:
            return "Le code fait \(GroupInput.codeLength) caractères, lettres et chiffres. Vérifie-le."
        }
    }
}

/// Validation des saisies des groupes, alignée sur les contraintes SQL de JAF-29
/// (`supabase/migrations/20261226000000_groups_sharing.sql`).
///
/// Les longueurs sont comptées en points de code Unicode, comme `char_length` côté Postgres.
public enum GroupInput {
    public static let groupNameMaxLength = 40
    public static let displayNameLength = 2...30
    public static let codeLength = 8
    /// Alphabet des codes : sans 0, O, 1 ni I, pour éviter les confusions à la lecture.
    public static let codeAlphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

    /// Nom de groupe sans espaces aux bords, 1 à 40 caractères.
    public static func groupName(_ text: String) throws -> String {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw GroupInputError.groupNameEmpty }
        guard name.unicodeScalars.count <= groupNameMaxLength else { throw GroupInputError.groupNameTooLong }
        return name
    }

    /// Pseudo sans espaces aux bords, 2 à 30 caractères, jamais un e-mail (pas de « @ »).
    public static func displayName(_ text: String) throws -> String {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.contains("@") else { throw GroupInputError.displayNameLooksLikeEmail }
        let length = name.unicodeScalars.count
        guard length >= displayNameLength.lowerBound else { throw GroupInputError.displayNameTooShort }
        guard length <= displayNameLength.upperBound else { throw GroupInputError.displayNameTooLong }
        return name
    }

    /// Code d'invitation normalisé : majuscules, sans espaces ni tirets ; 8 caractères de l'alphabet.
    public static func inviteCode(_ text: String) throws -> String {
        let code = String(text.uppercased().filter { !$0.isWhitespace && $0 != "-" })
        guard code.count == codeLength, code.allSatisfy({ codeAlphabet.contains($0) }) else {
            throw GroupInputError.invalidCode
        }
        return code
    }
}

/// Un groupe dont l'utilisateur fait partie (table `groups`, lue avec la RLS).
public struct GroupSummary: Codable, Equatable, Identifiable, Sendable {
    public let id: Int64
    public let name: String

    public init(id: Int64, name: String) {
        self.id = id
        self.name = name
    }
}

/// Un membre d'un groupe, tel que le renvoie `group_members_of` : pseudo et réglages de partage,
/// jamais d'e-mail.
public struct GroupMember: Codable, Equatable, Identifiable, Sendable {
    public let userId: UUID
    public let displayName: String
    public let shareWeightTrend: Bool
    public let shareWorkoutCount: Bool

    public var id: UUID { userId }

    public init(userId: UUID, displayName: String, shareWeightTrend: Bool = false, shareWorkoutCount: Bool = false) {
        self.userId = userId
        self.displayName = displayName
        self.shareWeightTrend = shareWeightTrend
        self.shareWorkoutCount = shareWorkoutCount
    }

    /// Ce que ce membre partage, en mots (« Ne partage rien pour l'instant » par défaut).
    public var sharingSummary: String {
        var parts: [String] = []
        if shareWeightTrend { parts.append("tendance du poids") }
        if shareWorkoutCount { parts.append("séances de la semaine") }
        guard let first = parts.first else { return "Ne partage rien pour l'instant" }
        let text = parts.count == 1 ? first : parts.joined(separator: " et ")
        return "Partage : " + text
    }

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case displayName = "display_name"
        case shareWeightTrend = "share_weight_trend"
        case shareWorkoutCount = "share_workout_count"
    }
}

/// Réglages de partage de l'utilisateur (table `sharing_settings`). Par défaut, rien n'est partagé
/// (décision JAF-14). Le poids exact et la variation en kg ne sont jamais partagés.
public struct SharingSettings: Codable, Equatable, Sendable {
    public var shareWeightTrend: Bool
    public var shareWorkoutCount: Bool

    /// Rien n'est partagé.
    public static let none = SharingSettings()

    public init(shareWeightTrend: Bool = false, shareWorkoutCount: Bool = false) {
        self.shareWeightTrend = shareWeightTrend
        self.shareWorkoutCount = shareWorkoutCount
    }

    enum CodingKeys: String, CodingKey {
        case shareWeightTrend = "share_weight_trend"
        case shareWorkoutCount = "share_workout_count"
    }
}
