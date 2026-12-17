/// Navigation du mode cuisine : une étape à la fois, sans jamais sortir des bornes.
/// Une recette sans étape donne une session vide (`isEmpty`), sur laquelle la navigation est sans effet.
public struct CookingSession: Equatable, Sendable {
    /// Nombre d'étapes de la recette (0 ou plus).
    public let stepCount: Int
    /// Index de l'étape affichée, à partir de 0 (toujours 0 pour une session vide).
    public private(set) var index: Int

    public init(stepCount: Int, index: Int = 0) {
        self.stepCount = max(0, stepCount)
        self.index = 0
        go(to: index)
    }

    /// `true` si la recette n'a aucune étape.
    public var isEmpty: Bool { stepCount == 0 }

    /// `true` sur la première étape (et pour une session vide).
    public var isFirst: Bool { index == 0 }

    /// `true` sur la dernière étape (et pour une session vide).
    public var isLast: Bool { index >= stepCount - 1 }

    /// Passe à l'étape suivante ; sans effet sur la dernière.
    public mutating func next() {
        go(to: index + 1)
    }

    /// Revient à l'étape précédente ; sans effet sur la première.
    public mutating func previous() {
        go(to: index - 1)
    }

    /// Va à l'étape `target`, ramenée dans les bornes (glissement de page).
    public mutating func go(to target: Int) {
        guard stepCount > 0 else {
            index = 0
            return
        }
        index = min(max(target, 0), stepCount - 1)
    }

    /// « Étape 2 sur 5 », ou « Aucune étape » pour une recette sans étape.
    public var progressText: String {
        isEmpty ? "Aucune étape" : "Étape \(index + 1) sur \(stepCount)"
    }
}

/// Rapprochement entre le texte d'une étape et les ingrédients de la recette.
/// Le modèle ne lie pas les étapes aux ingrédients : on cherche dans l'étape le premier mot
/// significatif du nom de l'aliment (avant la virgule, ex. « Riz blanc, cuit » → « riz »),
/// sans tenir compte des majuscules, des accents ni du pluriel en « s » ou « x ».
public enum StepIngredients {
    /// Indices (dans `ingredients`, dans l'ordre) des ingrédients cités dans l'étape.
    /// Un nom vide ou sans mot significatif n'est jamais cité.
    public static func ingredientsMentioned(in step: String, ingredients: [String]) -> [Int] {
        let stepWords = Set(words(in: step).map(singular))
        guard !stepWords.isEmpty else { return [] }
        return ingredients.indices.filter { index in
            guard let keyword = keyword(of: ingredients[index]) else { return false }
            return stepWords.contains(singular(keyword))
        }
    }

    /// Premier mot significatif du nom (avant la virgule), normalisé ; `nil` s'il n'y en a pas.
    static func keyword(of name: String) -> String? {
        let head = name.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        return words(in: head).first { $0.count >= 2 && !stopWords.contains($0) }
    }

    /// Mots du texte en minuscules, sans accents, « œ » → « oe », « æ » → « ae ».
    static func words(in text: String) -> [String] {
        normalized(text)
            .split { !$0.isLetter }
            .map(String.init)
    }

    static func normalized(_ text: String) -> String {
        var result = ""
        for scalar in text.lowercased().unicodeScalars {
            if scalar.properties.generalCategory == .nonspacingMark { continue }
            switch scalar {
            case "œ": result += "oe"
            case "æ": result += "ae"
            default:
                if let base = latinBase[scalar] {
                    result.append(base)
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result
    }

    /// Lettres accentuées vers leur lettre de base (les marques combinantes séparées sont retirées à part).
    private static let latinBase: [Unicode.Scalar: Character] = [
        "à": "a", "á": "a", "â": "a", "ä": "a", "ã": "a", "å": "a",
        "ç": "c",
        "è": "e", "é": "e", "ê": "e", "ë": "e",
        "ì": "i", "í": "i", "î": "i", "ï": "i",
        "ñ": "n",
        "ò": "o", "ó": "o", "ô": "o", "ö": "o", "õ": "o",
        "ù": "u", "ú": "u", "û": "u", "ü": "u",
        "ý": "y", "ÿ": "y",
    ]

    /// Retire un « s » ou un « x » final (pluriel), sur les mots de plus de 3 lettres.
    static func singular(_ word: String) -> String {
        guard word.count > 3, let last = word.last, last == "s" || last == "x" else { return word }
        return String(word.dropLast())
    }

    private static let stopWords: Set<String> = [
        "de", "du", "des", "la", "le", "les", "un", "une", "au", "aux", "et", "en", "a",
    ]
}
