import Foundation

/// Erreurs de lecture d'une ligne `profiles` venue du serveur.
public enum ProfileRowError: Error, Equatable, Sendable {
    /// Une colonne d'énumération contient une valeur inconnue de l'app.
    case unknownValue(column: String, value: String)
}

/// Ligne de la table Supabase `profiles` (colonnes métier uniquement).
///
/// Aucun nom ni e-mail : seul l'identifiant du compte (`auth.uid()`) relie la ligne à l'utilisateur.
/// Les préférences (`food_preferences`, `sport_preferences`) ne sont ni lues ni envoyées ici.
public struct ProfileRow: Codable, Equatable, Sendable {
    public let id: UUID
    public let weightKg: Double
    public let heightCm: Double
    public let ageYears: Int
    public let sex: String
    public let activity: String
    public let goal: String
    public let pace: String
    /// Horodatage du serveur ; `nil` pour une ligne pas encore envoyée.
    public let updatedAt: Date?

    /// Colonnes lues par l'app, dans l'ordre de la table.
    public static let selectedColumns = "id,weight_kg,height_cm,age_years,sex,activity,goal,pace,updated_at"

    enum CodingKeys: String, CodingKey {
        case id
        case weightKg = "weight_kg"
        case heightCm = "height_cm"
        case ageYears = "age_years"
        case sex
        case activity
        case goal
        case pace
        case updatedAt = "updated_at"
    }

    public init(
        id: UUID,
        weightKg: Double,
        heightCm: Double,
        ageYears: Int,
        sex: String,
        activity: String,
        goal: String,
        pace: String,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.weightKg = weightKg
        self.heightCm = heightCm
        self.ageYears = ageYears
        self.sex = sex
        self.activity = activity
        self.goal = goal
        self.pace = pace
        self.updatedAt = updatedAt
    }

    /// Ligne à envoyer pour ce profil. Poids arrondi à 2 décimales et taille à 1, comme les colonnes
    /// `numeric(5,2)` et `numeric(5,1)` : la valeur relue est identique à la valeur envoyée.
    public init(profile: UserProfile, userId: UUID, updatedAt: Date? = nil) {
        self.init(
            id: userId,
            weightKg: Self.round(profile.body.weightKg, decimals: 2),
            heightCm: Self.round(profile.body.heightCm, decimals: 1),
            ageYears: profile.body.ageYears,
            sex: profile.body.sex.rawValue,
            activity: profile.body.activity.rawValue,
            goal: profile.goal.rawValue,
            pace: profile.pace.rawValue,
            updatedAt: updatedAt
        )
    }

    /// Profil de l'app. Repasse par `BodyProfile` : une ligne hors bornes ne contourne pas les garde-fous.
    public func toUserProfile() throws -> UserProfile {
        guard let sex = Sex(rawValue: sex) else {
            throw ProfileRowError.unknownValue(column: "sex", value: self.sex)
        }
        guard let activity = ActivityLevel(rawValue: activity) else {
            throw ProfileRowError.unknownValue(column: "activity", value: self.activity)
        }
        guard let goal = Goal(rawValue: goal) else {
            throw ProfileRowError.unknownValue(column: "goal", value: self.goal)
        }
        guard let pace = Pace(rawValue: pace) else {
            throw ProfileRowError.unknownValue(column: "pace", value: self.pace)
        }
        let body = try BodyProfile(
            weightKg: weightKg,
            heightCm: heightCm,
            ageYears: ageYears,
            sex: sex,
            activity: activity
        )
        return UserProfile(body: body, goal: goal, pace: pace)
    }

    /// Colonnes modifiables par `UPDATE` (le droit SQL exclut `id` et les horodatages).
    public var updatePayload: ProfileUpdatePayload {
        ProfileUpdatePayload(
            weightKg: weightKg,
            heightCm: heightCm,
            ageYears: ageYears,
            sex: sex,
            activity: activity,
            goal: goal,
            pace: pace
        )
    }

    /// Colonnes envoyées par `INSERT` : l'identifiant et les colonnes métier, sans horodatage.
    public var insertPayload: ProfileInsertPayload {
        ProfileInsertPayload(id: id, fields: updatePayload)
    }

    static func round(_ value: Double, decimals: Int) -> Double {
        var factor = 1.0
        for _ in 0..<decimals { factor *= 10 }
        return (value * factor).rounded() / factor
    }
}

/// Corps d'un `UPDATE` de `profiles`.
public struct ProfileUpdatePayload: Encodable, Equatable, Sendable {
    public let weightKg: Double
    public let heightCm: Double
    public let ageYears: Int
    public let sex: String
    public let activity: String
    public let goal: String
    public let pace: String

    enum CodingKeys: String, CodingKey {
        case weightKg = "weight_kg"
        case heightCm = "height_cm"
        case ageYears = "age_years"
        case sex
        case activity
        case goal
        case pace
    }
}

/// Corps d'un `INSERT` de `profiles`.
public struct ProfileInsertPayload: Encodable, Equatable, Sendable {
    public let id: UUID
    public let fields: ProfileUpdatePayload

    enum CodingKeys: String, CodingKey {
        case id
        case weightKg = "weight_kg"
        case heightCm = "height_cm"
        case ageYears = "age_years"
        case sex
        case activity
        case goal
        case pace
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(fields.weightKg, forKey: .weightKg)
        try container.encode(fields.heightCm, forKey: .heightCm)
        try container.encode(fields.ageYears, forKey: .ageYears)
        try container.encode(fields.sex, forKey: .sex)
        try container.encode(fields.activity, forKey: .activity)
        try container.encode(fields.goal, forKey: .goal)
        try container.encode(fields.pace, forKey: .pace)
    }
}
