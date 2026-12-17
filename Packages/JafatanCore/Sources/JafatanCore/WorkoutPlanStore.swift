import Foundation

/// Programme sportif gardé sur l'iPhone (consultable hors ligne), lié au compte qui l'a reçu, avec
/// les saisies du mode séance pas encore envoyées au serveur.
public struct CachedWorkoutPlan: Codable, Equatable, Sendable {
    /// Compte propriétaire : un autre compte connecté sur le même iPhone ne le voit pas.
    public let ownerId: UUID
    /// Programme affiché, saisies en attente comprises.
    public let plan: StoredWorkoutPlan
    /// Séries saisies à envoyer (`workout_sets_done`), une par exercice et numéro de série.
    public let pendingSets: [DoneSet]
    /// Séances terminées à marquer `done` sur le serveur.
    public let pendingDone: [Int]
    /// Ressentis à envoyer (`workout_feedback`), un par séance (JAF-32).
    public let pendingFeedback: [WorkoutFeedback]
    /// Séances dont le ressenti doit déclencher l'ajustement des séances suivantes (JAF-32).
    public let pendingAdjust: [Int]
    public let savedAt: Date

    public init(
        ownerId: UUID,
        plan: StoredWorkoutPlan,
        pendingSets: [DoneSet] = [],
        pendingDone: [Int] = [],
        pendingFeedback: [WorkoutFeedback] = [],
        pendingAdjust: [Int] = [],
        savedAt: Date
    ) {
        self.ownerId = ownerId
        self.plan = plan
        self.pendingSets = pendingSets
        self.pendingDone = pendingDone
        self.pendingFeedback = pendingFeedback
        self.pendingAdjust = pendingAdjust
        self.savedAt = savedAt
    }

    enum CodingKeys: String, CodingKey {
        case ownerId, plan, pendingSets, pendingDone, pendingFeedback, pendingAdjust, savedAt
    }

    /// Un cache écrit avant JAF-32 (sans ressentis ni ajustements en attente) reste lisible.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ownerId = try container.decode(UUID.self, forKey: .ownerId)
        plan = try container.decode(StoredWorkoutPlan.self, forKey: .plan)
        pendingSets = try container.decodeIfPresent([DoneSet].self, forKey: .pendingSets) ?? []
        pendingDone = try container.decodeIfPresent([Int].self, forKey: .pendingDone) ?? []
        pendingFeedback = try container.decodeIfPresent([WorkoutFeedback].self, forKey: .pendingFeedback) ?? []
        pendingAdjust = try container.decodeIfPresent([Int].self, forKey: .pendingAdjust) ?? []
        savedAt = try container.decode(Date.self, forKey: .savedAt)
    }

    /// `true` tant qu'une saisie attend d'être envoyée.
    public var hasPending: Bool {
        !pendingSets.isEmpty || !pendingDone.isEmpty || !pendingFeedback.isEmpty || !pendingAdjust.isEmpty
    }

    /// Nombre de saisies en attente (séries, séances terminées, ressentis, ajustements).
    public var pendingCount: Int {
        pendingSets.count + pendingDone.count + pendingFeedback.count + pendingAdjust.count
    }

    /// Copie avec un autre programme et d'autres files (les champs omis sont gardés).
    private func with(
        plan: StoredWorkoutPlan? = nil,
        pendingSets: [DoneSet]? = nil,
        pendingDone: [Int]? = nil,
        pendingFeedback: [WorkoutFeedback]? = nil,
        pendingAdjust: [Int]? = nil,
        at date: Date
    ) -> CachedWorkoutPlan {
        CachedWorkoutPlan(
            ownerId: ownerId,
            plan: plan ?? self.plan,
            pendingSets: pendingSets ?? self.pendingSets,
            pendingDone: pendingDone ?? self.pendingDone,
            pendingFeedback: pendingFeedback ?? self.pendingFeedback,
            pendingAdjust: pendingAdjust ?? self.pendingAdjust,
            savedAt: date
        )
    }

    /// Enregistre une série : visible tout de suite dans le programme et ajoutée à la file d'envoi
    /// (une nouvelle saisie de la même série remplace l'ancienne).
    public func recording(_ set: DoneSet, at date: Date) -> CachedWorkoutPlan {
        var queue = pendingSets.filter { !$0.isSameSet(as: set) }
        queue.append(set)
        return with(plan: plan.recording(set), pendingSets: queue, at: date)
    }

    /// Marque une séance terminée et l'ajoute à la file d'envoi (une seule fois).
    public func markingDone(workoutId: Int, at date: Date) -> CachedWorkoutPlan {
        let queue = pendingDone.contains(workoutId) ? pendingDone : pendingDone + [workoutId]
        return with(plan: plan.markingDone(workoutId: workoutId), pendingDone: queue, at: date)
    }

    /// Ajoute un ressenti à la file (il remplace un ressenti en attente de la même séance) et
    /// demande l'ajustement des séances suivantes (une seule fois par séance).
    public func recordingFeedback(_ feedback: WorkoutFeedback, at date: Date) -> CachedWorkoutPlan {
        var queue = pendingFeedback.filter { $0.workoutId != feedback.workoutId }
        queue.append(feedback)
        let adjust = pendingAdjust.contains(feedback.workoutId)
            ? pendingAdjust : pendingAdjust + [feedback.workoutId]
        return with(pendingFeedback: queue, pendingAdjust: adjust, at: date)
    }

    /// Retire de la file ce qui a bien été envoyé (ou refusé définitivement par le serveur). Une
    /// série ou un ressenti saisis à nouveau pendant l'envoi (valeurs différentes) restent en file.
    public func removingSent(
        sets: [DoneSet] = [],
        done: [Int] = [],
        feedback: [WorkoutFeedback] = [],
        adjusted: [Int] = [],
        at date: Date
    ) -> CachedWorkoutPlan {
        with(
            pendingSets: pendingSets.filter { !sets.contains($0) },
            pendingDone: pendingDone.filter { !done.contains($0) },
            pendingFeedback: pendingFeedback.filter { !feedback.contains($0) },
            pendingAdjust: pendingAdjust.filter { !adjusted.contains($0) },
            at: date
        )
    }

    /// Remplace le programme par celui du serveur, en gardant par-dessus les saisies en attente
    /// (elles ne sont pas encore en base). Les saisies d'un autre programme restent en file.
    public func replacingPlan(with remote: StoredWorkoutPlan, at date: Date) -> CachedWorkoutPlan {
        var merged = remote
        let exerciseIds = Set(remote.workouts.flatMap { $0.exercises.map(\.id) })
        for set in pendingSets where exerciseIds.contains(set.workoutExerciseId) {
            merged = merged.recording(set)
        }
        for workoutId in pendingDone where merged.workout(id: workoutId) != nil {
            merged = merged.markingDone(workoutId: workoutId)
        }
        return with(plan: merged, at: date)
    }
}

/// Stockage local du dernier programme sportif (cache hors ligne et file d'envoi).
public protocol WorkoutPlanStore {
    /// Renvoie le programme enregistré, ou `nil` s'il n'y en a pas.
    func load() throws -> CachedWorkoutPlan?
    func save(_ cached: CachedWorkoutPlan) throws
    func delete() throws
}

extension WorkoutPlanStore {
    /// Le programme en cache de ce compte, ou `nil` (aucun cache, fichier illisible ou autre compte).
    public func cached(for ownerId: UUID) -> CachedWorkoutPlan? {
        guard let cached = try? load(), cached.ownerId == ownerId else { return nil }
        return cached
    }
}

/// Stockage local dans un fichier JSON (même modèle que `FileMealPlanStore`).
public struct FileWorkoutPlanStore: WorkoutPlanStore, Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() throws -> CachedWorkoutPlan? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(CachedWorkoutPlan.self, from: data)
    }

    public func save(_ cached: CachedWorkoutPlan) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(cached).write(to: fileURL, options: .atomic)
    }

    public func delete() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}
