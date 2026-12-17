import Foundation

/// Pesées enregistrées sur l'iPhone : copie des pesées du serveur (consultable hors ligne) et pesées
/// pas encore envoyées (`pending`), envoyées dès que le réseau revient.
public struct SavedWeighIns: Codable, Equatable, Sendable {
    /// Compte propriétaire : un autre compte connecté sur le même iPhone ne les voit pas.
    public let ownerId: UUID
    /// Dernières pesées connues du serveur.
    public let synced: [WeighIn]
    /// Pesées saisies sur l'iPhone et pas encore envoyées (une par jour).
    public let pending: [WeighIn]

    public init(ownerId: UUID, synced: [WeighIn], pending: [WeighIn]) {
        self.ownerId = ownerId
        self.synced = WeighInLog.merged(synced)
        self.pending = WeighInLog.merged(pending)
    }

    /// Historique affiché : le serveur complété par les pesées en attente (qui gagnent pour leur jour).
    public var all: [WeighIn] {
        WeighInLog.merging(server: synced, pending: pending)
    }

    /// Ajoute une pesée à envoyer ; elle remplace une pesée en attente du même jour.
    public func adding(pending weighIn: WeighIn) -> SavedWeighIns {
        SavedWeighIns(ownerId: ownerId, synced: synced,
                      pending: pending.filter { $0.day != weighIn.day } + [weighIn])
    }

    /// La pesée a été envoyée : elle passe dans `synced`. Si une nouvelle saisie du même jour est
    /// arrivée pendant l'envoi, elle reste en attente.
    public func markingSent(_ weighIn: WeighIn) -> SavedWeighIns {
        SavedWeighIns(
            ownerId: ownerId,
            synced: synced.filter { $0.day != weighIn.day } + [weighIn],
            pending: pending.filter { $0 != weighIn }
        )
    }

    /// Les pesées du serveur remplacent la copie locale ; les pesées en attente sont gardées.
    public func replacingSynced(_ server: [WeighIn]) -> SavedWeighIns {
        SavedWeighIns(ownerId: ownerId, synced: server, pending: pending)
    }

    public static func empty(ownerId: UUID) -> SavedWeighIns {
        SavedWeighIns(ownerId: ownerId, synced: [], pending: [])
    }
}

/// Stockage local des pesées (consultables et saisissables hors ligne).
public protocol WeighInStore {
    /// Renvoie les pesées enregistrées, ou `nil` s'il n'y en a pas.
    func load() throws -> SavedWeighIns?
    func save(_ saved: SavedWeighIns) throws
    func delete() throws
}

extension WeighInStore {
    /// Les pesées de ce compte, ou `nil` (rien d'enregistré, fichier illisible ou autre compte).
    public func weighIns(for ownerId: UUID) -> SavedWeighIns? {
        guard let saved = try? load(), saved.ownerId == ownerId else { return nil }
        return saved
    }
}

/// Stockage local dans un fichier JSON (même modèle que `FileShoppingListStore`).
public struct FileWeighInStore: WeighInStore, Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() throws -> SavedWeighIns? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(SavedWeighIns.self, from: data)
    }

    public func save(_ saved: SavedWeighIns) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(saved).write(to: fileURL, options: .atomic)
    }

    public func delete() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}
