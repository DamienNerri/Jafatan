import JafatanCore

/// Libellés affichés dans le questionnaire (les valeurs viennent de JafatanCore).
extension Sex {
    var label: String {
        switch self {
        case .male: return "Homme"
        case .female: return "Femme"
        }
    }
}

extension ActivityLevel {
    var label: String {
        switch self {
        case .sedentary: return "Sédentaire"
        case .light: return "Légèrement actif"
        case .moderate: return "Actif"
        case .active: return "Très actif"
        case .veryActive: return "Extrêmement actif"
        }
    }

    var detail: String {
        switch self {
        case .sedentary: return "Travail assis, peu de marche"
        case .light: return "Un peu de marche chaque jour"
        case .moderate: return "Souvent debout ou en mouvement"
        case .active: return "Métier physique ou beaucoup de marche"
        case .veryActive: return "Métier très physique toute la journée"
        }
    }
}

extension Goal {
    var label: String {
        switch self {
        case .loseWeight: return "Perdre du poids"
        case .gainMass: return "Prendre de la masse"
        }
    }

    var detail: String {
        switch self {
        case .loseWeight: return "Affiner ta silhouette en douceur"
        case .gainMass: return "Gagner du muscle avec un léger surplus"
        }
    }
}

extension Pace {
    var label: String {
        switch self {
        case .slow: return "Tranquille"
        case .moderate: return "Régulier"
        case .fast: return "Ambitieux"
        }
    }

    /// Ajustement calorique réel, lu dans JafatanCore (ex. « Déficit de 15 % »).
    func detail(for goal: Goal) -> String {
        let percent = Int((abs(NutritionCalculator.adjustment(goal: goal, pace: self)) * 100).rounded())
        switch goal {
        case .loseWeight: return "Déficit de \(percent) %"
        case .gainMass: return "Surplus de \(percent) %"
        }
    }
}
