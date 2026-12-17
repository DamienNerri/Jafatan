import Foundation
import UserNotifications

/// Autorisation des notifications locales, vue par le mode cuisine.
enum TimerAuthorization: Equatable {
    case notDetermined
    case authorized
    case denied
}

/// Notifications locales de fin de minuteur (injecté pour les tests).
/// Locales uniquement : aucun push distant, aucune capability (compatible Apple ID gratuit).
@MainActor
protocol TimerNotificationScheduling: AnyObject {
    func authorizationStatus() async -> TimerAuthorization
    /// Affiche la demande système ; `true` si l'utilisateur accepte.
    func requestAuthorization() async -> Bool
    /// Planifie une notification avec son dans `after` secondes (remplace celle de même `id`).
    func schedule(id: String, title: String, body: String, after: TimeInterval) async throws
    func cancel(ids: [String])
}

/// Implémentation réelle : `UNUserNotificationCenter`, déclencheur `UNTimeIntervalNotificationTrigger`.
@MainActor
final class UserNotificationTimerScheduler: TimerNotificationScheduling {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func authorizationStatus() async -> TimerAuthorization {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        default:
            return .authorized
        }
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func schedule(id: String, title: String, body: String, after: TimeInterval) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, after), repeats: false)
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    func cancel(ids: [String]) {
        guard !ids.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }
}

/// Affiche aussi les notifications quand l'appli est ouverte (bannière + son), pour que le minuteur
/// sonne même si l'écran du mode cuisine est affiché.
final class ForegroundNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }
}
