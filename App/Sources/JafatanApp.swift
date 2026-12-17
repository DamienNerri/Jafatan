import SwiftUI
import UserNotifications

@main
struct JafatanApp: App {
    /// Créés une seule fois ; `nil` si `Config/Secrets.xcconfig` n'est pas rempli.
    private let services: SupabaseServices? = SupabaseServices.makeDefault()
    /// Gardé ici : le centre de notifications ne retient pas son délégué.
    private let notificationDelegate = ForegroundNotificationDelegate()

    init() {
        // Minuteurs du mode cuisine et du repos en séance : bannière et son même appli ouverte.
        UNUserNotificationCenter.current().delegate = notificationDelegate
    }

    var body: some Scene {
        WindowGroup {
            RootView(
                remote: services?.profiles,
                auth: services?.auth,
                mealPlans: services?.mealPlans,
                favorites: services?.favorites,
                mealLogs: services?.mealLogs,
                shoppingLists: services?.shoppingLists,
                weighIns: services?.weighIns,
                groups: services?.groups,
                weeklyReviews: services?.weeklyReviews,
                workoutPlans: services?.workoutPlans
            )
        }
    }
}
