import Foundation
import JafatanCore

/// État du formulaire de ressenti affiché à la fin du mode séance (JAF-32) : difficulté, fatigue
/// et plaisir de 1 à 5, douleur oui/non avec les exercices concernés et la zone, commentaire
/// facultatif.
///
/// La saisie est validée en code (`WorkoutFeedbackInput`, mêmes bornes que la base), enregistrée
/// sur l'iPhone puis envoyée par `WorkoutPlanViewModel`, qui demande ensuite l'ajustement des
/// séances suivantes. Le commentaire n'est jamais envoyé à l'IA.
@MainActor
final class WorkoutFeedbackViewModel: ObservableObject {
    static let title = "Comment c'était ?"
    static let sendLabel = "Envoyer mon ressenti"
    static let difficultyLabels = ["Très facile", "Facile", "Correct", "Dur", "Très dur"]
    static let fatigueLabels = ["En forme", "Un peu fatigué", "Fatigué", "Très fatigué", "Épuisé"]
    static let enjoymentLabels = ["Pas du tout", "Bof", "Sympa", "Bien", "Génial"]

    let workout: StoredWorkout

    @Published var difficulty = 3
    @Published var fatigue = 3
    @Published var enjoyment = 3
    @Published var pain = false {
        didSet {
            if !pain {
                painArea = ""
                painExerciseIds = []
            }
        }
    }
    @Published var painArea = ""
    @Published private(set) var painExerciseIds: Set<Int> = []
    @Published var comment = ""
    /// Erreur de saisie ; rien n'est enregistré.
    @Published private(set) var errorMessage: String?
    /// `true` pendant l'enregistrement : un double appui sur « Envoyer » est ignoré.
    @Published private(set) var isSaving = false
    /// `true` une fois le ressenti enregistré (envoyé ou en file hors ligne).
    @Published private(set) var isSent = false
    /// Message après l'envoi : ajustement fait, prudence en cas de douleur, ou envoi en attente.
    @Published private(set) var resultMessage: String?

    private let planViewModel: WorkoutPlanViewModel

    init(workout: StoredWorkout, planViewModel: WorkoutPlanViewModel) {
        self.workout = workout
        self.planViewModel = planViewModel
    }

    /// Exercices de la séance, à cocher en cas de douleur.
    var exercises: [StoredWorkoutExercise] { workout.exercises }

    func isPainful(_ exerciseId: Int) -> Bool { painExerciseIds.contains(exerciseId) }

    func togglePainful(_ exerciseId: Int) {
        guard pain, exercises.contains(where: { $0.id == exerciseId }) else { return }
        if painExerciseIds.contains(exerciseId) {
            painExerciseIds.remove(exerciseId)
        } else {
            painExerciseIds.insert(exerciseId)
        }
    }

    /// Libellé d'une note (« 4 · Dur »).
    static func label(_ value: Int, in labels: [String]) -> String {
        let index = min(max(value, 1), labels.count) - 1
        return "\(value) · \(labels[index])"
    }

    /// Valide puis enregistre le ressenti (iPhone puis serveur) et lance l'ajustement.
    func submit() async {
        guard !isSaving, !isSent else { return }
        let feedback: WorkoutFeedback
        do {
            feedback = try WorkoutFeedbackInput.validate(
                workoutId: workout.id,
                difficulty: difficulty,
                fatigue: fatigue,
                enjoyment: enjoyment,
                pain: pain,
                painArea: painArea,
                painExerciseIds: painExerciseIds,
                exerciseIds: exercises.map(\.id),
                comment: comment
            )
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? WorkoutPlanServiceError.unknown.message
            return
        }
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        resultMessage = await planViewModel.saveFeedback(feedback)
        isSent = true
    }

    func dismissError() {
        errorMessage = nil
    }
}
