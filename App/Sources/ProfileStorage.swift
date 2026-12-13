import Foundation
import JafatanCore

/// Emplacement du profil sur l'iPhone (dossier Application Support de l'app).
enum ProfileStorage {
    static func defaultStore() -> FileProfileStore {
        let fileManager = FileManager.default
        let base = (try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fileManager.temporaryDirectory
        return FileProfileStore(fileURL: base.appendingPathComponent("Jafatan/profile.json"))
    }
}
