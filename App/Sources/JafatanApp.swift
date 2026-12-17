import SwiftUI

@main
struct JafatanApp: App {
    /// Créés une seule fois ; `nil` si `Config/Secrets.xcconfig` n'est pas rempli.
    private let services: SupabaseServices? = SupabaseServices.makeDefault()

    var body: some Scene {
        WindowGroup {
            RootView(
                remote: services?.profiles,
                auth: services?.auth,
                mealPlans: services?.mealPlans,
                favorites: services?.favorites,
                mealLogs: services?.mealLogs
            )
        }
    }
}
