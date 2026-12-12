import Foundation

/// Stockage du profil de l'utilisateur.
public protocol ProfileStore {
    /// Renvoie le profil enregistré, ou `nil` s'il n'y en a pas encore.
    func load() throws -> UserProfile?
    func save(_ profile: UserProfile) throws
    func delete() throws
}

/// Stockage local dans un fichier JSON. La synchro Supabase viendra plus tard.
public struct FileProfileStore: ProfileStore, Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() throws -> UserProfile? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(UserProfile.self, from: data)
    }

    public func save(_ profile: UserProfile) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(profile).write(to: fileURL, options: .atomic)
    }

    public func delete() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}
