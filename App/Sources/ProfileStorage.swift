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

    /// Cache hors ligne du dernier plan de repas, à côté du profil.
    static func defaultMealPlanStore() -> FileMealPlanStore {
        FileMealPlanStore(fileURL: applicationSupport().appendingPathComponent("Jafatan/meal-plan.json"))
    }

    /// Cache hors ligne des recettes favorites, à côté du profil.
    static func defaultFavoritesStore() -> FileFavoritesStore {
        FileFavoritesStore(fileURL: applicationSupport().appendingPathComponent("Jafatan/favorites.json"))
    }

    /// Liste de courses consultable hors ligne, à côté du profil.
    static func defaultShoppingListStore() -> FileShoppingListStore {
        FileShoppingListStore(fileURL: applicationSupport().appendingPathComponent("Jafatan/shopping-list.json"))
    }

    /// Pesées consultables et saisissables hors ligne, à côté du profil.
    static func defaultWeighInStore() -> FileWeighInStore {
        FileWeighInStore(fileURL: applicationSupport().appendingPathComponent("Jafatan/weigh-ins.json"))
    }

    /// Programme sportif consultable hors ligne, avec les séries en attente d'envoi (JAF-31).
    static func defaultWorkoutPlanStore() -> FileWorkoutPlanStore {
        FileWorkoutPlanStore(fileURL: applicationSupport().appendingPathComponent("Jafatan/workout-plan.json"))
    }

    private static func applicationSupport() -> URL {
        let fileManager = FileManager.default
        return (try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fileManager.temporaryDirectory
    }
}
