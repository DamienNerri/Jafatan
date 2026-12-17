import Foundation

/// Erreurs de lecture d'une ligne `profiles` venue du serveur.
public enum ProfileRowError: Error, Equatable, Sendable {
    /// Une colonne d'énumération contient une valeur inconnue de l'app.
    case unknownValue(column: String, value: String)
}

/// Contenu d'une colonne jsonb de préférences (`food_preferences`, `sport_preferences`).
public enum PreferencesColumn<Preferences> {
    /// `{}` (valeur par défaut du serveur) : préférences pas encore remplies.
    case empty
    case value(Preferences)
    /// Objet illisible, hors bornes ou avec une valeur d'énumération inconnue (tout ou rien : aucune
    /// récupération partielle). `toUserProfile()` lit ce bloc comme « non rempli » (`nil`) sans invalider
    /// le profil physique ni l'autre bloc ; la colonne n'est jamais renvoyée au serveur tant qu'il n'est
    /// pas rempli de nouveau.
    case invalid

    public init(_ preferences: Preferences?) {
        self = preferences.map { .value($0) } ?? .empty
    }

    /// Préférences à envoyer, ou `nil` pour ne pas toucher à la colonne.
    public var preferences: Preferences? {
        if case let .value(preferences) = self { return preferences }
        return nil
    }
}

extension PreferencesColumn: Equatable where Preferences: Equatable {}
extension PreferencesColumn: Sendable where Preferences: Sendable {}

/// Contenu de la colonne jsonb `food_preferences`.
public typealias FoodPreferencesColumn = PreferencesColumn<FoodPreferences>
/// Contenu de la colonne jsonb `sport_preferences`.
public typealias SportPreferencesColumn = PreferencesColumn<SportPreferences>

/// Ligne de la table Supabase `profiles` (colonnes métier uniquement).
///
/// Aucun nom ni e-mail : seul l'identifiant du compte (`auth.uid()`) relie la ligne à l'utilisateur.
/// `food_preferences` et `sport_preferences` sont lues et envoyées.
public struct ProfileRow: Codable, Equatable, Sendable {
    public let id: UUID
    public let weightKg: Double
    public let heightCm: Double
    public let ageYears: Int
    public let sex: String
    public let activity: String
    public let goal: String
    public let pace: String
    public let foodPreferences: FoodPreferencesColumn
    public let sportPreferences: SportPreferencesColumn
    /// Ajustement du bilan hebdomadaire (JAF-30) : LU seulement. Jamais envoyé (ni dans `updatePayload`
    /// ni dans `insertPayload`) : seul le serveur l'écrit. Absent : 0 ; borné à [−300 ; +300].
    public let calorieAdjustmentKcal: Int
    /// Horodatage du serveur ; `nil` pour une ligne pas encore envoyée.
    public let updatedAt: Date?

    /// Colonnes lues par l'app, dans l'ordre des `CodingKeys`.
    public static let selectedColumns = "id,weight_kg,height_cm,age_years,sex,activity,goal,pace,food_preferences,sport_preferences,calorie_adjustment_kcal,updated_at"

    enum CodingKeys: String, CodingKey {
        case id
        case weightKg = "weight_kg"
        case heightCm = "height_cm"
        case ageYears = "age_years"
        case sex
        case activity
        case goal
        case pace
        case foodPreferences = "food_preferences"
        case sportPreferences = "sport_preferences"
        case calorieAdjustmentKcal = "calorie_adjustment_kcal"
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
        foodPreferences: FoodPreferences? = nil,
        sportPreferences: SportPreferences? = nil,
        calorieAdjustmentKcal: Int = 0,
        updatedAt: Date? = nil
    ) {
        self.init(
            id: id,
            weightKg: weightKg,
            heightCm: heightCm,
            ageYears: ageYears,
            sex: sex,
            activity: activity,
            goal: goal,
            pace: pace,
            foodPreferencesColumn: FoodPreferencesColumn(foodPreferences),
            sportPreferencesColumn: SportPreferencesColumn(sportPreferences),
            calorieAdjustmentKcal: calorieAdjustmentKcal,
            updatedAt: updatedAt
        )
    }

    /// Ligne avec le contenu brut des colonnes de préférences (`.invalid` compris), comme relue du serveur.
    public init(
        id: UUID,
        weightKg: Double,
        heightCm: Double,
        ageYears: Int,
        sex: String,
        activity: String,
        goal: String,
        pace: String,
        foodPreferencesColumn: FoodPreferencesColumn,
        sportPreferencesColumn: SportPreferencesColumn,
        calorieAdjustmentKcal: Int = 0,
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
        self.foodPreferences = foodPreferencesColumn
        self.sportPreferences = sportPreferencesColumn
        self.calorieAdjustmentKcal = NutritionCalculator.clampedAdjustment(calorieAdjustmentKcal)
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        weightKg = try container.decode(Double.self, forKey: .weightKg)
        heightCm = try container.decode(Double.self, forKey: .heightCm)
        ageYears = try container.decode(Int.self, forKey: .ageYears)
        sex = try container.decode(String.self, forKey: .sex)
        activity = try container.decode(String.self, forKey: .activity)
        goal = try container.decode(String.self, forKey: .goal)
        pace = try container.decode(String.self, forKey: .pace)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        calorieAdjustmentKcal = NutritionCalculator.clampedAdjustment(
            (try? container.decodeIfPresent(Int.self, forKey: .calorieAdjustmentKcal)) ?? 0
        )
        foodPreferences = Self.decodePreferences(FoodPreferences.self, forKey: .foodPreferences, from: container)
        sportPreferences = Self.decodePreferences(SportPreferences.self, forKey: .sportPreferences, from: container)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(weightKg, forKey: .weightKg)
        try container.encode(heightCm, forKey: .heightCm)
        try container.encode(ageYears, forKey: .ageYears)
        try container.encode(sex, forKey: .sex)
        try container.encode(activity, forKey: .activity)
        try container.encode(goal, forKey: .goal)
        try container.encode(pace, forKey: .pace)
        if let preferences = foodPreferences.preferences {
            try container.encode(preferences, forKey: .foodPreferences)
        } else {
            try container.encode([String: String](), forKey: .foodPreferences)
        }
        if let preferences = sportPreferences.preferences {
            try container.encode(preferences, forKey: .sportPreferences)
        } else {
            try container.encode([String: String](), forKey: .sportPreferences)
        }
        try container.encode(calorieAdjustmentKcal, forKey: .calorieAdjustmentKcal)
        try container.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }

    /// Colonne absente ou `{}` : pas de préférences. Objet invalide : `.invalid`, sans faire échouer
    /// la lecture de toute la ligne (l'erreur sort dans `toUserProfile()`).
    private static func decodePreferences<Preferences: Decodable>(
        _ type: Preferences.Type,
        forKey key: CodingKeys,
        from container: KeyedDecodingContainer<CodingKeys>
    ) -> PreferencesColumn<Preferences> {
        guard container.contains(key),
              (try? container.decodeNil(forKey: key)) == false else { return .empty }
        guard let object = try? container.nestedContainer(keyedBy: AnyCodingKey.self, forKey: key) else {
            return .invalid
        }
        if object.allKeys.isEmpty { return .empty }
        guard let preferences = try? container.decode(Preferences.self, forKey: key) else {
            return .invalid
        }
        return .value(preferences)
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
            foodPreferences: profile.food,
            sportPreferences: profile.sport,
            calorieAdjustmentKcal: profile.calorieAdjustmentKcal,
            updatedAt: updatedAt
        )
    }

    /// Profil de l'app. Repasse par `BodyProfile`, `FoodPreferences` et `SportPreferences` : une ligne hors bornes ne contourne
    /// pas les garde-fous.
    ///
    /// Lève une erreur seulement pour le profil physique (énumération inconnue, valeur hors bornes).
    /// Chaque bloc de préférences est lu indépendamment : un bloc illisible devient `nil` (« non rempli »),
    /// l'app redemande ce bloc, et le reste du profil reste valide.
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
        let food: FoodPreferences?
        switch foodPreferences {
        case .empty: food = nil
        case let .value(preferences): food = preferences
        // Pas de récupération partielle : mieux vaut redemander que perdre une allergie en silence.
        case .invalid: food = nil
        }
        let sport: SportPreferences?
        switch sportPreferences {
        case .empty: sport = nil
        case let .value(preferences): sport = preferences
        case .invalid: sport = nil
        }
        return UserProfile(
            body: body,
            goal: goal,
            pace: pace,
            food: food,
            sport: sport,
            calorieAdjustmentKcal: calorieAdjustmentKcal
        )
    }

    /// Colonnes modifiables par `UPDATE` (le droit SQL exclut `id` et les horodatages).
    /// `food_preferences` et `sport_preferences` ne sont envoyées que si elles sont remplies : un profil
    /// sans préférences (ou dont le bloc était illisible) n'efface pas celles déjà enregistrées sur le serveur.
    public var updatePayload: ProfileUpdatePayload {
        ProfileUpdatePayload(
            weightKg: weightKg,
            heightCm: heightCm,
            ageYears: ageYears,
            sex: sex,
            activity: activity,
            goal: goal,
            pace: pace,
            foodPreferences: foodPreferences.preferences,
            sportPreferences: sportPreferences.preferences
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
    /// `nil` : la colonne n'est pas envoyée (encodage synthétisé avec `encodeIfPresent`).
    public let foodPreferences: FoodPreferences?
    /// `nil` : la colonne n'est pas envoyée.
    public let sportPreferences: SportPreferences?

    enum CodingKeys: String, CodingKey {
        case weightKg = "weight_kg"
        case heightCm = "height_cm"
        case ageYears = "age_years"
        case sex
        case activity
        case goal
        case pace
        case foodPreferences = "food_preferences"
        case sportPreferences = "sport_preferences"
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
        case foodPreferences = "food_preferences"
        case sportPreferences = "sport_preferences"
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
        try container.encodeIfPresent(fields.foodPreferences, forKey: .foodPreferences)
        try container.encodeIfPresent(fields.sportPreferences, forKey: .sportPreferences)
    }
}

/// Clé quelconque, pour lister les clés d'un objet JSON.
struct AnyCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}
