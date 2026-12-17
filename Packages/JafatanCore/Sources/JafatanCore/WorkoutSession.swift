import Foundation

/// Navigation du mode séance : un exercice à la fois, ses séries dans l'ordre. État pur, sans réseau.
///
/// La position courante est toujours la première série non faite à partir de l'exercice affiché :
/// les séries déjà enregistrées (séance reprise après une fermeture) sont sautées.
public struct WorkoutSession: Equatable, Sendable {
    /// Une série d'un exercice : index de l'exercice (à partir de 0) et numéro de série (à partir de 1).
    public struct SetPosition: Hashable, Sendable {
        public let exerciseIndex: Int
        public let setNumber: Int

        public init(exerciseIndex: Int, setNumber: Int) {
            self.exerciseIndex = exerciseIndex
            self.setNumber = setNumber
        }
    }

    /// Nombre de séries prévues, exercice par exercice.
    public let setCounts: [Int]
    /// Séries déjà faites.
    public private(set) var completed: Set<SetPosition>
    /// Série affichée, `nil` quand la séance est terminée (ou vide).
    public private(set) var current: SetPosition?

    /// - Parameters:
    ///   - setCounts: séries prévues par exercice, dans l'ordre (une valeur négative compte pour 0).
    ///   - completed: séries déjà faites (les positions hors bornes sont ignorées).
    public init(setCounts: [Int], completed: Set<SetPosition> = []) {
        let counts = setCounts.map { max(0, $0) }
        self.setCounts = counts
        self.completed = completed.filter { position in
            counts.indices.contains(position.exerciseIndex)
                && (1...max(1, counts[position.exerciseIndex])).contains(position.setNumber)
                && counts[position.exerciseIndex] > 0
        }
        self.current = nil
        self.current = firstPending(fromExercise: 0)
    }

    /// Session d'une séance enregistrée, avec les séries déjà faites du programme.
    public init(workout: StoredWorkout, doneSets: [DoneSet]) {
        let indexById = Dictionary(
            workout.exercises.enumerated().map { ($1.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let done = doneSets.compactMap { set -> SetPosition? in
            guard let index = indexById[set.workoutExerciseId] else { return nil }
            return SetPosition(exerciseIndex: index, setNumber: set.setNumber)
        }
        self.init(setCounts: workout.exercises.map(\.sets), completed: Set(done))
    }

    /// `true` si la séance n'a aucune série à faire.
    public var isEmpty: Bool { setCounts.allSatisfy { $0 == 0 } }

    /// `true` quand il ne reste plus de série à afficher (toutes faites, exercices passés, ou séance vide).
    public var isFinished: Bool { current == nil }

    /// Index de l'exercice affiché (le dernier une fois la séance terminée, 0 si elle est vide).
    public var exerciseIndex: Int { current?.exerciseIndex ?? max(0, setCounts.count - 1) }

    /// Numéro de la série affichée (à partir de 1), `nil` une fois terminée.
    public var setNumber: Int? { current?.setNumber }

    /// `true` sur le dernier exercice.
    public var isLastExercise: Bool { exerciseIndex >= setCounts.count - 1 }

    public func isDone(exerciseIndex: Int, setNumber: Int) -> Bool {
        completed.contains(SetPosition(exerciseIndex: exerciseIndex, setNumber: setNumber))
    }

    /// Nombre de séries faites de l'exercice.
    public func doneCount(exerciseIndex: Int) -> Int {
        completed.filter { $0.exerciseIndex == exerciseIndex }.count
    }

    /// Coche la série affichée et passe à la suivante (même exercice, sinon exercice suivant).
    /// - Returns: la série cochée, ou `nil` si la séance est déjà terminée.
    @discardableResult
    public mutating func completeSet() -> SetPosition? {
        guard let done = current else { return nil }
        completed.insert(done)
        current = firstPending(fromExercise: done.exerciseIndex)
        return done
    }

    /// Passe à l'exercice suivant sans finir les séries restantes ; sur le dernier, termine la séance.
    public mutating func nextExercise() {
        guard let position = current else { return }
        current = firstPending(fromExercise: position.exerciseIndex + 1)
    }

    /// « Exercice 2 sur 5 · Série 3 sur 4 », ou « Séance terminée ».
    public var progressText: String {
        guard let current else { return isEmpty ? "Aucun exercice" : "Séance terminée" }
        return "Exercice \(current.exerciseIndex + 1) sur \(setCounts.count) · "
            + "Série \(current.setNumber) sur \(setCounts[current.exerciseIndex])"
    }

    /// Première série non faite à partir de l'exercice `start` (inclus), dans l'ordre.
    private func firstPending(fromExercise start: Int) -> SetPosition? {
        guard start < setCounts.count else { return nil }
        for index in max(0, start)..<setCounts.count where setCounts[index] > 0 {
            for number in 1...setCounts[index] {
                let position = SetPosition(exerciseIndex: index, setNumber: number)
                if !completed.contains(position) { return position }
            }
        }
        return nil
    }
}

/// Erreurs de saisie d'une série, avec un message en français.
public enum WorkoutSetInputError: Error, Equatable, Sendable, LocalizedError {
    case repsMissing
    case repsInvalid
    case loadInvalid
    case loadStep

    public var errorDescription: String? {
        switch self {
        case .repsMissing:
            return "Indique le nombre de répétitions faites."
        case .repsInvalid:
            return "Les répétitions vont de \(WorkoutSetInput.repsRange.lowerBound) à \(WorkoutSetInput.repsRange.upperBound)."
        case .loadInvalid:
            return "La charge va de 0 à \(Int(WorkoutSetInput.loadRange.upperBound)) kg (laisse vide au poids du corps)."
        case .loadStep:
            return "La charge se note par pas de 0,5 kg."
        }
    }
}

/// Saisie d'une série en mode séance : répétitions et charge, préremplies et modifiables.
/// Bornes identiques aux contraintes de `workout_sets_done` : une saisie hors bornes est refusée
/// et rien n'est enregistré.
public enum WorkoutSetInput {
    /// Répétitions faites (`reps_done between 0 and 100`).
    public static let repsRange: ClosedRange<Int> = 0...100
    /// Charge en kg (`load_kg between 0 and 500`).
    public static let loadRange: ClosedRange<Double> = 0...500
    /// Pas de la charge, en kg.
    public static let loadStep = 0.5

    /// Valeurs validées d'une série.
    public struct Values: Equatable, Sendable {
        public let reps: Int
        /// `nil` : au poids du corps.
        public let loadKg: Double?

        public init(reps: Int, loadKg: Double?) {
            self.reps = reps
            self.loadKg = loadKg
        }
    }

    /// Lit les textes saisis (virgule acceptée pour la charge ; charge vide = poids du corps).
    public static func validate(reps repsText: String, load loadText: String) throws -> Values {
        let trimmedReps = repsText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedReps.isEmpty else { throw WorkoutSetInputError.repsMissing }
        guard let reps = NumberInput.integer(trimmedReps), repsRange.contains(reps) else {
            throw WorkoutSetInputError.repsInvalid
        }
        let trimmedLoad = loadText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLoad.isEmpty else { return Values(reps: reps, loadKg: nil) }
        guard let load = NumberInput.decimal(trimmedLoad), loadRange.contains(load) else {
            throw WorkoutSetInputError.loadInvalid
        }
        let steps = load / loadStep
        guard abs(steps - steps.rounded()) < 1e-9 else { throw WorkoutSetInputError.loadStep }
        return Values(reps: reps, loadKg: steps.rounded() * loadStep)
    }

    /// Valeurs proposées pour une série : la dernière série saisie de l'exercice, sinon les
    /// répétitions et la charge prévues.
    public static func prefill(for exercise: StoredWorkoutExercise, doneSets: [DoneSet]) -> Values {
        let last = doneSets
            .filter { $0.workoutExerciseId == exercise.id }
            .max { ($0.doneAt, $0.setNumber) < ($1.doneAt, $1.setNumber) }
        if let last {
            return Values(reps: last.repsDone, loadKg: last.loadKg)
        }
        return Values(reps: exercise.reps, loadKg: exercise.plannedLoadKg)
    }

    /// Texte d'un champ de répétitions.
    public static func repsText(_ reps: Int) -> String { String(reps) }

    /// Texte d'un champ de charge : « 62,5 », « 80 », vide au poids du corps.
    public static func loadText(_ loadKg: Double?) -> String {
        guard let loadKg else { return "" }
        return NumberInput.format(loadKg)
    }
}
