import UIKit

/// Contrôle de la mise en veille automatique de l'écran (injecté pour les tests).
@MainActor
protocol ScreenAwakeControlling: AnyObject {
    /// `true` : l'écran ne se met pas en veille.
    var isIdleTimerDisabled: Bool { get set }
}

/// Implémentation réelle : `UIApplication.shared.isIdleTimerDisabled`.
@MainActor
final class UIApplicationScreenAwake: ScreenAwakeControlling {
    var isIdleTimerDisabled: Bool {
        get { UIApplication.shared.isIdleTimerDisabled }
        set { UIApplication.shared.isIdleTimerDisabled = newValue }
    }
}
