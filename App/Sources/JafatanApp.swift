import SwiftUI

@main
struct JafatanApp: App {
    /// Créé une seule fois ; `nil` si `Config/Secrets.xcconfig` n'est pas rempli.
    private let auth: AuthService? = SupabaseAuthService.makeDefault()

    var body: some Scene {
        WindowGroup {
            RootView(auth: auth)
        }
    }
}
