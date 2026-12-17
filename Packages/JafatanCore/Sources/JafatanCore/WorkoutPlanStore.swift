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
    public let savedAt: Date

    public init(
        ownerId: UUID,
        plan: StoredWorkoutPlan,
        pendingSets: [DoneSet] = [],
        pendingDone: [Int] = [],
        savedAt: Date
    ) {
        self.ownerId = ownerId
        self.plan = plan
        self.pendingSets = pendingSets
        self.pendingDone = pendingDone
        self.savedAt = savedAt
    }

    /// `true` tant qu'une saisie attend d'être envoyée.
    public var hasPending: Bool { !pendingSets.isEmpty || !pendingDone.isEmpty }

    /// Enregistre une série : visible tout de suite dans le programme et ajoutée à la file d'envoi
    /// (une nouvelle saisie de la même série remplace l'ancienne).
    public func recording(_ set: DoneSet, at date: Date) -> CachedWorkoutPlan {
        var queue = pendingSets.filter { !$0.isSameSet(as: set) }
        queue.append(set)
        return CachedWorkoutPlan(ownerId: ownerId, plan: plan.recording(set), pendingSets: queue,
                                 pendingDone: pendingDone, savedAt: date)
    }

    /// Marque une séance terminée et l'ajoute à la file d'envoi (une seule fois).
    public func markingDone(workoutId: Int, at date: Date) -> CachedWorkoutPlan {
        let queue = pendingDone.contains(workoutId) ? pendingDone : pendingDone + [workoutId]
        return CachedWorkoutPlan(ownerId: ownerId, plan: plan.markingDone(workoutId: workoutId),
                                 pendingSets: pendingSets, pendingDone: queue, savedAt: date)
    }

    /// Retire de la file ce qui a bien été envoyé. Une série saisie à nouveau pendant l'envoi
    /// (valeurs différentes) reste en file.
    public func removingSent(sets: [DoneSet], done: [Int], at date: Date) -> CachedWorkoutPlan {
        CachedWorkoutPlan(
            ownerId: ownerId,
            plan: plan,
            pendingSets: pendingSets.filter { !sets.contains($0) },
            pendingDone: pendingDone.filter { !done.contains($0) },
            savedAt: date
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
        return CachedWorkoutPlan(ownerId: ownerId, plan: merged, pendingSets: pendingSets,
                                 pendingDone: pendingDone, savedAt: date)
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
