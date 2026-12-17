import Foundation

/// Plan de repas gardé sur l'iPhone pour le mode hors ligne, lié au compte qui l'a reçu.
public struct CachedMealPlan: Codable, Equatable, Sendable {
    /// Compte propriétaire : un autre compte connecté sur le même iPhone ne le voit pas.
    public let ownerId: UUID
    public let plan: StoredMealPlan
    public let savedAt: Date

    public init(ownerId: UUID, plan: StoredMealPlan, savedAt: Date) {
        self.ownerId = ownerId
        self.plan = plan
        self.savedAt = savedAt
    }
}

/// Stockage local du dernier plan de repas (cache hors ligne).
public protocol MealPlanStore {
    /// Renvoie le plan enregistré, ou `nil` s'il n'y en a pas.
    func load() throws -> CachedMealPlan?
    func save(_ cached: CachedMealPlan) throws
    func delete() throws
}

extension MealPlanStore {
    /// Le plan en cache de ce compte, ou `nil` (aucun cache, fichier illisible ou autre compte).
    public func cachedPlan(for ownerId: UUID) -> StoredMealPlan? {
        guard let cached = try? load(), cached.ownerId == ownerId else { return nil }
        return cached.plan
    }
}

/// Stockage local dans un fichier JSON (même modèle que `FileProfileStore`).
public struct FileMealPlanStore: MealPlanStore, Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() throws -> CachedMealPlan? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(CachedMealPlan.self, from: data)
    }

    public func save(_ cached: CachedMealPlan) throws {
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
