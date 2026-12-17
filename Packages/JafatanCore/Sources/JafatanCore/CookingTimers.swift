import Foundation

/// Un minuteur du mode cuisine. En marche, il a une heure de fin (`endDate`) ; en pause, il garde
/// le temps restant figé (`pausedRemaining`). Le temps restant est toujours recalculé depuis
/// l'heure de fin : aucune dérive si l'appli est suspendue en arrière-plan.
public struct CookingTimer: Equatable, Sendable {
    /// Durée demandée au départ, en secondes.
    public let duration: TimeInterval
    /// Heure de fin quand le minuteur tourne ; `nil` en pause.
    public fileprivate(set) var endDate: Date?
    /// Temps restant figé pendant la pause ; `nil` quand le minuteur tourne.
    public fileprivate(set) var pausedRemaining: TimeInterval?

    public var isPaused: Bool { pausedRemaining != nil }

    /// Temps restant à l'instant `now`, jamais négatif.
    public func remaining(at now: Date) -> TimeInterval {
        if let pausedRemaining { return max(0, pausedRemaining) }
        guard let endDate else { return 0 }
        return max(0, endDate.timeIntervalSince(now))
    }
}

/// Minuteurs du mode cuisine, un au plus par étape (index à partir de 0), plusieurs en parallèle.
/// État pur : l'horloge est passée en paramètre (`now`), pour des tests sans attente.
public struct CookingTimers: Equatable, Sendable {
    /// Durée maximale d'un minuteur : 24 h.
    public static let maximumDuration: TimeInterval = 24 * 60 * 60

    public private(set) var timers: [Int: CookingTimer] = [:]

    public init() {}

    /// Index des étapes qui ont un minuteur (en marche, en pause ou terminé non annulé), triés.
    public var active: [Int] { timers.keys.sorted() }

    public func timer(step: Int) -> CookingTimer? { timers[step] }

    public func isActive(step: Int) -> Bool { timers[step] != nil }

    public func isPaused(step: Int) -> Bool { timers[step]?.isPaused ?? false }

    /// Lance un minuteur de `seconds` secondes sur l'étape (plafonné à 24 h).
    /// Sans effet si un minuteur existe déjà sur l'étape ou si la durée est nulle ou négative.
    /// - Returns: `true` si un minuteur a été lancé.
    @discardableResult
    public mutating func start(step: Int, seconds: Int, now: Date) -> Bool {
        guard timers[step] == nil, seconds > 0 else { return false }
        let duration = min(TimeInterval(seconds), Self.maximumDuration)
        timers[step] = CookingTimer(duration: duration, endDate: now.addingTimeInterval(duration), pausedRemaining: nil)
        return true
    }

    /// Met en pause : fige le temps restant. Sans effet si pas de minuteur, déjà en pause ou terminé.
    /// - Returns: `true` si le minuteur a été mis en pause.
    @discardableResult
    public mutating func pause(step: Int, now: Date) -> Bool {
        guard var timer = timers[step], !timer.isPaused, !isFinished(step: step, at: now) else { return false }
        timer.pausedRemaining = timer.remaining(at: now)
        timer.endDate = nil
        timers[step] = timer
        return true
    }

    /// Reprend un minuteur en pause : nouvelle heure de fin = `now` + temps restant.
    /// - Returns: le temps restant si le minuteur a repris, `nil` sinon.
    @discardableResult
    public mutating func resume(step: Int, now: Date) -> TimeInterval? {
        guard var timer = timers[step], let paused = timer.pausedRemaining else { return nil }
        timer.pausedRemaining = nil
        timer.endDate = now.addingTimeInterval(paused)
        timers[step] = timer
        return paused
    }

    /// Supprime le minuteur de l'étape. - Returns: `true` s'il existait.
    @discardableResult
    public mutating func cancel(step: Int) -> Bool {
        timers.removeValue(forKey: step) != nil
    }

    /// Supprime tous les minuteurs. - Returns: les étapes qui en avaient un.
    @discardableResult
    public mutating func cancelAll() -> [Int] {
        let steps = active
        timers.removeAll()
        return steps
    }

    /// Temps restant de l'étape à l'instant `now` (0 sans minuteur ; jamais négatif).
    public func remaining(step: Int, at now: Date) -> TimeInterval {
        timers[step]?.remaining(at: now) ?? 0
    }

    /// `true` si le minuteur de l'étape tourne et que son heure de fin est passée.
    public func isFinished(step: Int, at now: Date) -> Bool {
        guard let timer = timers[step], !timer.isPaused else { return false }
        return timer.remaining(at: now) <= 0
    }

    /// Temps arrondi à la seconde supérieure, affiché « 9:05 », ou « 1:02:00 » au-delà d'une heure.
    public static func formatted(_ seconds: TimeInterval) -> String {
        let total = seconds.isFinite ? max(0, Int(seconds.rounded(.up))) : 0
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        let twoDigits: (Int) -> String = { $0 < 10 ? "0\($0)" : "\($0)" }
        if hours > 0 {
            return "\(hours):\(twoDigits(minutes)):\(twoDigits(secs))"
        }
        return "\(minutes):\(twoDigits(secs))"
    }

    /// Durée lisible pour un bouton : « 45 s », « 10 min », « 1 h 30 », « 2 h ».
    public static func durationLabel(seconds: Int) -> String {
        let total = max(0, seconds)
        if total < 60 { return "\(total) s" }
        let minutes = (total + 30) / 60
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        if rest == 0 { return "\(hours) h" }
        return "\(hours) h \(rest < 10 ? "0" : "")\(rest)"
    }
}
