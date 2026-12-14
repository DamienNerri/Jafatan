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
        case .sedentary: return "Travail assis, peu ou pas de sport"
        case .light: return "Sport 1 à 3 fois par semaine"
        case .moderate: return "Sport 3 à 5 fois par semaine"
        case .active: return "Sport 6 à 7 fois par semaine ou métier physique"
        case .veryActive: return "Sport intense chaque jour et métier physique"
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

extension Diet {
    var label: String {
        switch self {
        case .omnivore: return "Omnivore"
        case .vegetarian: return "Végétarien"
        case .vegan: return "Vegan"
        case .pescatarian: return "Pesco-végétarien"
        }
    }

    var detail: String {
        switch self {
        case .omnivore: return "Tu manges de tout"
        case .vegetarian: return "Ni viande ni poisson"
        case .vegan: return "Aucun produit d'origine animale"
        case .pescatarian: return "Poisson oui, viande non"
        }
    }
}

extension Allergen {
    var label: String {
        switch self {
        case .gluten: return "Gluten"
        case .crustaceans: return "Crustacés"
        case .eggs: return "Œufs"
        case .fish: return "Poissons"
        case .peanuts: return "Arachides"
        case .soy: return "Soja"
        case .milk: return "Lait"
        case .nuts: return "Fruits à coque"
        case .celery: return "Céleri"
        case .mustard: return "Moutarde"
        case .sesame: return "Sésame"
        case .sulphites: return "Sulfites"
        case .lupin: return "Lupin"
        case .molluscs: return "Mollusques"
        }
    }
}

extension Budget {
    var label: String {
        switch self {
        case .tight: return "Serré"
        case .normal: return "Normal"
        case .generous: return "Large"
        }
    }
}

extension SportLevel {
    var label: String {
        switch self {
        case .beginner: return "Débutant"
        case .intermediate: return "Intermédiaire"
        case .advanced: return "Confirmé"
        }
    }

    var detail: String {
        switch self {
        case .beginner: return "Tu débutes ou tu reprends après une longue pause"
        case .intermediate: return "Tu t'entraînes régulièrement depuis quelques mois"
        case .advanced: return "Tu t'entraînes depuis longtemps et tu connais les mouvements"
        }
    }
}

extension Equipment {
    var label: String {
        switch self {
        case .fullGym: return "Salle complète"
        case .dumbbells: return "Haltères"
        case .bodyweight: return "Poids du corps"
        case .resistanceBands: return "Élastiques"
        case .kettlebell: return "Kettlebell"
        case .pullUpBar: return "Barre de traction"
        case .bench: return "Banc"
        }
    }
}

extension Weekday {
    var label: String {
        switch self {
        case .monday: return "Lundi"
        case .tuesday: return "Mardi"
        case .wednesday: return "Mercredi"
        case .thursday: return "Jeudi"
        case .friday: return "Vendredi"
        case .saturday: return "Samedi"
        case .sunday: return "Dimanche"
        }
    }
}
