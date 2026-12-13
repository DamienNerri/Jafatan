/// Sexe utilisé par la formule de Mifflin-St Jeor.
public enum Sex: String, Codable, CaseIterable, Sendable {
    case male
    case female
}

/// Objectif de l'utilisateur.
public enum Goal: String, Codable, CaseIterable, Sendable {
    case loseWeight
    case gainMass
}

/// Vitesse de progression choisie par l'utilisateur.
public enum Pace: String, Codable, CaseIterable, Sendable {
    case slow
    case moderate
    case fast
}

/// Niveau d'activité quotidien (hors séances planifiées), avec le facteur multiplicateur du métabolisme de base.
public enum ActivityLevel: String, Codable, CaseIterable, Sendable {
    case sedentary
    case light
    case moderate
    case active
    case veryActive

    public var factor: Double {
        switch self {
        case .sedentary: return 1.2
        case .light: return 1.375
        case .moderate: return 1.55
        case .active: return 1.725
        case .veryActive: return 1.9
        }
    }
}

/// Erreurs de validation d'un profil.
public enum BodyProfileError: Error, Equatable, Sendable {
    case weightOutOfRange
    case heightOutOfRange
    case ageOutOfRange
}

/// Profil physique d'un utilisateur. Les bornes servent de garde-fou contre les saisies absurdes.
public struct BodyProfile: Codable, Equatable, Sendable {
    public static let weightRangeKg: ClosedRange<Double> = 30...300
    public static let heightRangeCm: ClosedRange<Double> = 120...230
    /// Jafatan est réservé aux adultes.
    public static let ageRangeYears: ClosedRange<Int> = 18...100

    public let weightKg: Double
    public let heightCm: Double
    public let ageYears: Int
    public let sex: Sex
    public let activity: ActivityLevel

    public init(weightKg: Double, heightCm: Double, ageYears: Int, sex: Sex, activity: ActivityLevel) throws {
        guard Self.weightRangeKg.contains(weightKg) else { throw BodyProfileError.weightOutOfRange }
        guard Self.heightRangeCm.contains(heightCm) else { throw BodyProfileError.heightOutOfRange }
        guard Self.ageRangeYears.contains(ageYears) else { throw BodyProfileError.ageOutOfRange }
        self.weightKg = weightKg
        self.heightCm = heightCm
        self.ageYears = ageYears
        self.sex = sex
        self.activity = activity
    }

    private enum CodingKeys: String, CodingKey {
        case weightKg, heightCm, ageYears, sex, activity
    }

    /// Le décodage repasse par les bornes : un fichier modifié à la main ne peut pas contourner les garde-fous.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            weightKg: try container.decode(Double.self, forKey: .weightKg),
            heightCm: try container.decode(Double.self, forKey: .heightCm),
            ageYears: try container.decode(Int.self, forKey: .ageYears),
            sex: try container.decode(Sex.self, forKey: .sex),
            activity: try container.decode(ActivityLevel.self, forKey: .activity)
        )
    }
}
