import Foundation

/// Type de séance. Les rawValue sont celles de la colonne `workouts.kind`.
public enum WorkoutKind: String, Codable, CaseIterable, Sendable {
    case strength
    case cardio
    case mobility
    case fixedActivity = "fixed_activity"

    /// Libellé affiché dans l'app.
    public var label: String {
        switch self {
        case .strength: return "Renforcement"
        case .cardio: return "Cardio"
        case .mobility: return "Mobilité"
        case .fixedActivity: return "Activité fixe"
        }
    }
}

/// Statut d'une séance. Les rawValue sont celles de la colonne `workouts.status`.
public enum WorkoutStatus: String, Codable, CaseIterable, Sendable {
    case planned
    case done
    case skipped
}

/// Un exercice prévu dans une séance (table `workout_exercises`).
public struct StoredWorkoutExercise: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    /// Ordre dans la séance, à partir de 1.
    public let position: Int
    public let exerciseName: String
    /// Nombre de séries prévues (1 à 20).
    public let sets: Int
    /// Répétitions prévues par série (1 à 100).
    public let reps: Int
    /// Charge prévue en kg, `nil` pour un exercice au poids du corps.
    public let plannedLoadKg: Double?
    /// Repos après chaque série, en secondes (0 à 600).
    public let restSeconds: Int

    public init(
        id: Int,
        position: Int,
        exerciseName: String,
        sets: Int,
        reps: Int,
        plannedLoadKg: Double? = nil,
        restSeconds: Int = 60
    ) {
        self.id = id
        self.position = position
        self.exerciseName = exerciseName
        self.sets = sets
        self.reps = reps
        self.plannedLoadKg = plannedLoadKg
        self.restSeconds = restSeconds
    }

    enum CodingKeys: String, CodingKey {
        case id
        case position
        case exerciseName = "exercise_name"
        case sets
        case reps
        case plannedLoadKg = "planned_load_kg"
        case restSeconds = "rest_seconds"
    }
}

/// Une séance d'un programme (table `workouts`), avec ses exercices triés par position.
public struct StoredWorkout: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let scheduledOn: PlanDay
    public let kind: WorkoutKind
    /// Nom de l'activité fixe (club, cours…), `nil` pour une séance générée.
    public let fixedActivityName: String?
    public let durationMinutes: Int
    public let status: WorkoutStatus
    public let exercises: [StoredWorkoutExercise]

    public init(
        id: Int,
        scheduledOn: PlanDay,
        kind: WorkoutKind,
        fixedActivityName: String? = nil,
        durationMinutes: Int,
        status: WorkoutStatus = .planned,
        exercises: [StoredWorkoutExercise] = []
    ) {
        self.id = id
        self.scheduledOn = scheduledOn
        self.kind = kind
        self.fixedActivityName = fixedActivityName
        self.durationMinutes = durationMinutes
        self.status = status
        self.exercises = exercises.sorted { $0.position < $1.position }
    }

    enum CodingKeys: String, CodingKey {
        case id
        case scheduledOn = "scheduled_on"
        case kind
        case fixedActivityName = "fixed_activity_name"
        case durationMinutes = "duration_minutes"
        case status
        // Nom de la relation imbriquée renvoyée par PostgREST.
        case exercises = "workout_exercises"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(Int.self, forKey: .id),
            scheduledOn: try container.decode(PlanDay.self, forKey: .scheduledOn),
            kind: try container.decode(WorkoutKind.self, forKey: .kind),
            fixedActivityName: try container.decodeIfPresent(String.self, forKey: .fixedActivityName),
            durationMinutes: try container.decode(Int.self, forKey: .durationMinutes),
            status: try container.decodeIfPresent(WorkoutStatus.self, forKey: .status) ?? .planned,
            exercises: try container.decodeIfPresent([StoredWorkoutExercise].self, forKey: .exercises) ?? []
        )
    }

    /// `true` pour une activité fixe (club, cours…) : pas de mode séance.
    public var isFixedActivity: Bool { kind == .fixedActivity }

    /// Titre affiché : le nom de l'activité fixe, sinon le type de séance.
    public var title: String {
        if let fixedActivityName, !fixedActivityName.isEmpty { return fixedActivityName }
        return kind.label
    }

    /// `true` si le mode séance peut être ouvert : séance générée, avec au moins un exercice.
    public var canStartSession: Bool { !isFixedActivity && !exercises.isEmpty }

    /// La même séance avec un autre statut.
    public func with(status: WorkoutStatus) -> StoredWorkout {
        StoredWorkout(id: id, scheduledOn: scheduledOn, kind: kind, fixedActivityName: fixedActivityName,
                      durationMinutes: durationMinutes, status: status, exercises: exercises)
    }
}

/// Une série réalisée (table `workout_sets_done`) : répétitions et charge vraiment faites.
/// Une seule ligne par exercice et numéro de série : une nouvelle saisie remplace l'ancienne.
public struct DoneSet: Codable, Equatable, Sendable {
    public let workoutExerciseId: Int
    /// Numéro de la série, à partir de 1.
    public let setNumber: Int
    public let repsDone: Int
    /// Charge en kg, `nil` au poids du corps.
    public let loadKg: Double?
    public let doneAt: Date

    public init(workoutExerciseId: Int, setNumber: Int, repsDone: Int, loadKg: Double?, doneAt: Date) {
        self.workoutExerciseId = workoutExerciseId
        self.setNumber = setNumber
        self.repsDone = repsDone
        self.loadKg = loadKg
        self.doneAt = doneAt
    }

    /// `true` si les deux séries désignent la même ligne (même exercice, même numéro).
    public func isSameSet(as other: DoneSet) -> Bool {
        workoutExerciseId == other.workoutExerciseId && setNumber == other.setNumber
    }

    enum CodingKeys: String, CodingKey {
        case workoutExerciseId = "workout_exercise_id"
        case setNumber = "set_number"
        case repsDone = "reps_done"
        case loadKg = "load_kg"
        case doneAt = "done_at"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        workoutExerciseId = try container.decode(Int.self, forKey: .workoutExerciseId)
        setNumber = try container.decode(Int.self, forKey: .setNumber)
        repsDone = try container.decode(Int.self, forKey: .repsDone)
        loadKg = try container.decodeIfPresent(Double.self, forKey: .loadKg)
        doneAt = try container.decode(Date.self, forKey: .doneAt)
    }

    /// `load_kg` est toujours écrit, `null` compris : une charge effacée doit l'être aussi en base.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(workoutExerciseId, forKey: .workoutExerciseId)
        try container.encode(setNumber, forKey: .setNumber)
        try container.encode(repsDone, forKey: .repsDone)
        if let loadKg {
            try container.encode(loadKg, forKey: .loadKg)
        } else {
            try container.encodeNil(forKey: .loadKg)
        }
        try container.encode(doneAt, forKey: .doneAt)
    }
}

/// Programme sportif d'une semaine (table `workout_plans`), avec ses séances et les séries déjà faites.
public struct StoredWorkoutPlan: Codable, Equatable, Sendable {
    public let id: Int
    /// Lundi de la semaine couverte.
    public let weekStart: PlanDay
    /// Séances triées par jour puis par identifiant.
    public let workouts: [StoredWorkout]
    public let doneSets: [DoneSet]

    public init(id: Int, weekStart: PlanDay, workouts: [StoredWorkout], doneSets: [DoneSet] = []) {
        self.id = id
        self.weekStart = weekStart
        self.workouts = workouts.sorted { ($0.scheduledOn, $0.id) < ($1.scheduledOn, $1.id) }
        self.doneSets = doneSets
    }

    enum CodingKeys: String, CodingKey {
        case id
        case weekStart = "week_start"
        case workouts
        case doneSets = "done_sets"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(Int.self, forKey: .id),
            weekStart: try container.decode(PlanDay.self, forKey: .weekStart),
            workouts: try container.decodeIfPresent([StoredWorkout].self, forKey: .workouts) ?? [],
            doneSets: try container.decodeIfPresent([DoneSet].self, forKey: .doneSets) ?? []
        )
    }

    /// Les 7 jours de la semaine, du lundi au dimanche.
    public var days: [PlanDay] { (0..<7).map { weekStart.adding(days: $0) } }

    /// `true` si le jour fait partie de la semaine du programme.
    public func covers(_ day: PlanDay) -> Bool {
        weekStart <= day && day <= weekStart.adding(days: 6)
    }

    /// Séances (et activités fixes) prévues ce jour-là ; vide = jour de repos.
    public func workouts(on day: PlanDay) -> [StoredWorkout] {
        workouts.filter { $0.scheduledOn == day }
    }

    public func workout(id: Int) -> StoredWorkout? {
        workouts.first { $0.id == id }
    }

    /// Séries déjà faites d'un exercice, triées par numéro.
    public func doneSets(forExercise exerciseId: Int) -> [DoneSet] {
        doneSets.filter { $0.workoutExerciseId == exerciseId }.sorted { $0.setNumber < $1.setNumber }
    }

    /// Séries déjà faites des exercices d'une séance.
    public func doneSets(for workout: StoredWorkout) -> [DoneSet] {
        let ids = Set(workout.exercises.map(\.id))
        return doneSets.filter { ids.contains($0.workoutExerciseId) }
    }

    /// Le programme avec cette série enregistrée (remplace la saisie précédente de la même série).
    public func recording(_ set: DoneSet) -> StoredWorkoutPlan {
        var sets = doneSets.filter { !$0.isSameSet(as: set) }
        sets.append(set)
        return StoredWorkoutPlan(id: id, weekStart: weekStart, workouts: workouts, doneSets: sets)
    }

    /// Le programme avec la séance `workoutId` marquée terminée (sans effet si elle n'existe pas).
    public func markingDone(workoutId: Int) -> StoredWorkoutPlan {
        let updated = workouts.map { $0.id == workoutId ? $0.with(status: .done) : $0 }
        return StoredWorkoutPlan(id: id, weekStart: weekStart, workouts: updated, doneSets: doneSets)
    }
}

/// Semaine d'un programme sportif : du lundi au dimanche (comme `workout_plans.week_start`).
public enum WorkoutWeek {
    /// Le lundi de la semaine du jour donné.
    public static func weekStart(for day: PlanDay) -> PlanDay {
        // `weekday` : 1 = dimanche, 2 = lundi… 7 = samedi.
        let daysSinceMonday = (day.weekday + 5) % 7
        return day.adding(days: -daysSinceMonday)
    }
}
