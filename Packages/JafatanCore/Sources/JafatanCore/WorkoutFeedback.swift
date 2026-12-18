import Foundation

/// Ressenti après une séance (`workout_feedback`, JAF-32) : difficulté, fatigue et plaisir de 1 à 5,
/// douleur oui/non avec sa zone et les exercices concernés, commentaire facultatif.
///
/// Le commentaire est un texte libre personnel : il est enregistré mais jamais envoyé à l'IA.
public struct WorkoutFeedback: Codable, Equatable, Sendable {
    public let workoutId: Int
    public let difficulty: Int
    public let fatigue: Int
    public let enjoyment: Int
    public let pain: Bool
    /// Zone de douleur (« genou droit »), `nil` sans douleur.
    public let painArea: String?
    /// Exercices de la séance signalés douloureux, vide sans douleur.
    public let painExerciseIds: [Int]
    public let comment: String?

    public init(
        workoutId: Int,
        difficulty: Int,
        fatigue: Int,
        enjoyment: Int,
        pain: Bool = false,
        painArea: String? = nil,
        painExerciseIds: [Int] = [],
        comment: String? = nil
    ) {
        self.workoutId = workoutId
        self.difficulty = difficulty
        self.fatigue = fatigue
        self.enjoyment = enjoyment
        self.pain = pain
        self.painArea = painArea
        self.painExerciseIds = painExerciseIds
        self.comment = comment
    }

    enum CodingKeys: String, CodingKey {
        case workoutId = "workout_id"
        case difficulty, fatigue, enjoyment, pain
        case painArea = "pain_area"
        case painExerciseIds = "pain_exercise_ids"
        case comment
    }

    /// `pain_area` et `comment` sont toujours envoyés, `null` compris (une mise à jour efface
    /// l'ancienne valeur).
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(workoutId, forKey: .workoutId)
        try container.encode(difficulty, forKey: .difficulty)
        try container.encode(fatigue, forKey: .fatigue)
        try container.encode(enjoyment, forKey: .enjoyment)
        try container.encode(pain, forKey: .pain)
        try container.encode(painArea, forKey: .painArea)
        try container.encode(painExerciseIds, forKey: .painExerciseIds)
        try container.encode(comment, forKey: .comment)
    }
}

/// Erreurs de saisie du ressenti, avec un message en français.
public enum WorkoutFeedbackInputError: Error, Equatable, Sendable, LocalizedError {
    case scaleInvalid
    case painDetailsMissing
    case painAreaTooLong
    case commentTooLong

    public var errorDescription: String? {
        switch self {
        case .scaleInvalid:
            return "Note chaque ressenti de \(WorkoutFeedbackInput.scaleRange.lowerBound) à \(WorkoutFeedbackInput.scaleRange.upperBound)."
        case .painDetailsMissing:
            return "Dis-nous où tu as mal, ou coche l'exercice concerné."
        case .painAreaTooLong:
            return "La zone de douleur tient en \(WorkoutFeedbackInput.maxPainAreaLength) caractères au plus."
        case .commentTooLong:
            return "Ton commentaire tient en \(WorkoutFeedbackInput.maxCommentLength) caractères au plus."
        }
    }
}

/// Validation du formulaire de ressenti. Bornes identiques aux contraintes de `workout_feedback` :
/// une saisie hors bornes est refusée et rien n'est enregistré.
public enum WorkoutFeedbackInput {
    /// Échelle des ressentis (`between 1 and 5`).
    public static let scaleRange: ClosedRange<Int> = 1...5
    /// Zone de douleur (`char_length(btrim(pain_area)) between 1 and 80`).
    public static let maxPainAreaLength = 80
    /// Commentaire (`char_length(comment) <= 500`).
    public static let maxCommentLength = 500
    /// Exercices douloureux au plus (`cardinality(pain_exercise_ids) <= 20`).
    public static let maxPainExercises = 20

    /// Ressenti validé : textes rognés (vides → `nil`), zone et exercices ignorés sans douleur,
    /// exercices limités à ceux de la séance (`exerciseIds`), sans doublon, triés.
    public static func validate(
        workoutId: Int,
        difficulty: Int,
        fatigue: Int,
        enjoyment: Int,
        pain: Bool,
        painArea: String,
        painExerciseIds: Set<Int>,
        exerciseIds: [Int],
        comment: String
    ) throws -> WorkoutFeedback {
        guard [difficulty, fatigue, enjoyment].allSatisfy({ scaleRange.contains($0) }) else {
            throw WorkoutFeedbackInputError.scaleInvalid
        }
        var area: String?
        var ids: [Int] = []
        if pain {
            let trimmedArea = painArea.trimmingCharacters(in: .whitespacesAndNewlines)
            // Points de code, comme `char_length` en SQL.
            guard trimmedArea.unicodeScalars.count <= maxPainAreaLength else {
                throw WorkoutFeedbackInputError.painAreaTooLong
            }
            area = trimmedArea.isEmpty ? nil : trimmedArea
            let allowed = Set(exerciseIds)
            ids = Array(painExerciseIds.filter { allowed.contains($0) }.sorted().prefix(maxPainExercises))
            guard area != nil || !ids.isEmpty else { throw WorkoutFeedbackInputError.painDetailsMissing }
        }
        let trimmedComment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedComment.unicodeScalars.count <= maxCommentLength else {
            throw WorkoutFeedbackInputError.commentTooLong
        }
        return WorkoutFeedback(
            workoutId: workoutId,
            difficulty: difficulty,
            fatigue: fatigue,
            enjoyment: enjoyment,
            pain: pain,
            painArea: area,
            painExerciseIds: ids,
            comment: trimmedComment.isEmpty ? nil : trimmedComment
        )
    }
}
