import Foundation
import Supabase

/// Services Supabase de l'app, partageant un seul client (donc une seule session).
struct SupabaseServices {
    let auth: SupabaseAuthService
    let profiles: SupabaseRemoteProfileStore
    let mealPlans: SupabaseMealPlanService
    let favorites: SupabaseFavoritesService
    let mealLogs: SupabaseMealLogService
    let shoppingLists: SupabaseShoppingListService
    let weighIns: SupabaseWeighInService
    let groups: SupabaseGroupService
    let weeklyReviews: SupabaseWeeklyReviewService
    let workoutPlans: SupabaseWorkoutPlanService

    init(config: AppConfig) {
        let client = SupabaseClient(supabaseURL: config.supabaseURL, supabaseKey: config.supabaseAnonKey)
        auth = SupabaseAuthService(client: client)
        profiles = SupabaseRemoteProfileStore(client: client)
        mealPlans = SupabaseMealPlanService(client: client)
        favorites = SupabaseFavoritesService(client: client)
        mealLogs = SupabaseMealLogService(client: client)
        shoppingLists = SupabaseShoppingListService(client: client)
        weighIns = SupabaseWeighInService(client: client)
        groups = SupabaseGroupService(client: client)
        weeklyReviews = SupabaseWeeklyReviewService(client: client)
        workoutPlans = SupabaseWorkoutPlanService(client: client)
    }

    /// Services prêts à l'emploi, ou `nil` si `Config/Secrets.xcconfig` n'est pas rempli.
    static func makeDefault() -> SupabaseServices? {
        AppConfig.fromBundle().map { SupabaseServices(config: $0) }
    }
}
