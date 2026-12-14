import Foundation

/// Stockage local du profil (cache hors ligne de la table Supabase `profiles`).
public protocol ProfileStore {
    /// Renvoie le profil enregistré, ou `nil` s'il n'y en a pas encore.
    func load() throws -> CachedProfile?
    func save(_ cached: CachedProfile) throws
    func delete() throws
}

/// Stockage local dans un fichier JSON.
public struct FileProfileStore: ProfileStore, Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Lit le fichier. L'ancien format (un `UserProfile` nu, avant la synchro) reste lisible :
    /// il devient un profil sans propriétaire, très ancien et en attente d'envoi.
    public func load() throws -> CachedProfile? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if json?["profile"] != nil {
            return try decoder.decode(CachedProfile.self, from: data)
        }
        let legacy = try decoder.decode(UserProfile.self, from: data)
        return CachedProfile(ownerId: nil, profile: legacy, updatedAt: .distantPast, pendingUpload: true)
    }

    public func save(_ cached: CachedProfile) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(cached).write(to: fileURL, options: .atomic)
    }

    public func delete() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}
