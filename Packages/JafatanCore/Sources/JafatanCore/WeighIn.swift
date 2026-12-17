import Foundation

/// Erreurs de saisie d'une pesée (messages en français, tutoiement).
public enum WeighInError: Error, Equatable, LocalizedError {
    /// Le texte saisi n'est pas un nombre (vide, « abc »…).
    case invalidNumber
    /// Poids hors des bornes de `BodyProfile.weightRangeKg` (garde-fou santé).
    case weightOutOfRange
    /// Pesée datée d'un jour à venir.
    case futureDay

    public var errorDescription: String? {
        switch self {
        case .invalidNumber:
            return "Entre ton poids en kilos, par exemple 72,5."
        case .weightOutOfRange:
            let range = BodyProfile.weightRangeKg
            return "Ton poids doit être compris entre \(Int(range.lowerBound)) et \(Int(range.upperBound)) kg."
        case .futureDay:
            return "Tu ne peux pas enregistrer une pesée dans le futur."
        }
    }
}

/// Une pesée : un poids pour un jour calendaire (une seule par jour, la dernière remplace la précédente).
///
/// Le jour est choisi dans l'app, dans le fuseau de l'iPhone (`PlanDay(date, in: .current)`), jamais
/// déduit de `measuredAt` en UTC. Les bornes sont celles du profil (`BodyProfile.weightRangeKg`).
public struct WeighIn: Codable, Equatable, Identifiable, Sendable {
    /// Jour de la pesée (colonne `measured_on`).
    public let day: PlanDay
    /// Poids en kg, arrondi à 2 décimales comme la colonne `numeric(5,2)`.
    public let weightKg: Double
    /// Instant de la saisie (colonne `measured_at`) : départage deux saisies du même jour.
    public let measuredAt: Date

    public var id: PlanDay { day }

    /// Lève `weightOutOfRange` si le poids sort de `BodyProfile.weightRangeKg`.
    public init(day: PlanDay, weightKg: Double, measuredAt: Date) throws {
        guard weightKg.isFinite, BodyProfile.weightRangeKg.contains(weightKg) else {
            throw WeighInError.weightOutOfRange
        }
        self.day = day
        self.weightKg = WeighIn.rounded(weightKg)
        self.measuredAt = measuredAt
    }

    /// Pesée saisie dans l'app : texte (virgule acceptée), jour choisi, pas de jour à venir.
    public static func entry(text: String, day: PlanDay, today: PlanDay, at date: Date) throws -> WeighIn {
        guard let value = NumberInput.decimal(text) else { throw WeighInError.invalidNumber }
        guard day <= today else { throw WeighInError.futureDay }
        return try WeighIn(day: day, weightKg: value, measuredAt: date)
    }

    /// Arrondi à 2 décimales (précision de la colonne `weight_kg`).
    static func rounded(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    private enum CodingKeys: String, CodingKey {
        case day, weightKg, measuredAt
    }

    /// Le décodage repasse par les bornes : un fichier modifié à la main ne contourne pas les garde-fous.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            day: try container.decode(PlanDay.self, forKey: .day),
            weightKg: try container.decode(Double.self, forKey: .weightKg),
            measuredAt: try container.decode(Date.self, forKey: .measuredAt)
        )
    }
}

/// Ligne de la table `weigh_ins` telle que l'app la lit et l'envoie. Ni `id` ni `user_id` : le serveur
/// prend `auth.uid()` et le droit `UPDATE` exclut ces colonnes (l'upsert échouerait sinon, voir JAF-12).
public struct WeighInRow: Codable, Equatable, Sendable {
    public let weightKg: Double
    public let measuredOn: PlanDay
    public let measuredAt: Date

    public init(weightKg: Double, measuredOn: PlanDay, measuredAt: Date) {
        self.weightKg = weightKg
        self.measuredOn = measuredOn
        self.measuredAt = measuredAt
    }

    public init(_ weighIn: WeighIn) {
        self.init(weightKg: weighIn.weightKg, measuredOn: weighIn.day, measuredAt: weighIn.measuredAt)
    }

    /// La pesée correspondante ; lève si le poids sort des bornes.
    public func weighIn() throws -> WeighIn {
        try WeighIn(day: measuredOn, weightKg: weightKg, measuredAt: measuredAt)
    }

    enum CodingKeys: String, CodingKey {
        case weightKg = "weight_kg"
        case measuredOn = "measured_on"
        case measuredAt = "measured_at"
    }
}

/// Historique des pesées : une par jour, triées du plus ancien au plus récent.
public enum WeighInLog {
    /// Fusionne des pesées : pour un même jour, la plus récente (`measuredAt`) gagne ; à égalité,
    /// la dernière de la liste. Résultat trié par jour croissant.
    public static func merged(_ weighIns: [WeighIn]) -> [WeighIn] {
        var byDay: [PlanDay: WeighIn] = [:]
        for weighIn in weighIns {
            if let existing = byDay[weighIn.day], existing.measuredAt > weighIn.measuredAt { continue }
            byDay[weighIn.day] = weighIn
        }
        return byDay.values.sorted { $0.day < $1.day }
    }

    /// Pesées du serveur complétées par les pesées pas encore envoyées : une pesée en attente
    /// gagne toujours pour son jour (c'est la dernière saisie sur l'iPhone).
    public static func merging(server: [WeighIn], pending: [WeighIn]) -> [WeighIn] {
        let pendingMerged = merged(pending)
        let pendingDays = Set(pendingMerged.map(\.day))
        return merged(server.filter { !pendingDays.contains($0.day) } + pendingMerged)
    }
}

/// Période affichée sur la courbe de poids.
public enum WeightPeriod: String, CaseIterable, Codable, Sendable {
    case week
    case month
    case all

    /// Nombre de jours couverts (aujourd'hui compris), `nil` pour tout l'historique.
    public var days: Int? {
        switch self {
        case .week: return 7
        case .month: return 30
        case .all: return nil
        }
    }

    public var label: String {
        switch self {
        case .week: return "7 jours"
        case .month: return "30 jours"
        case .all: return "Tout"
        }
    }

    /// Premier jour (inclus) de la période se terminant `today`, `nil` pour tout l'historique.
    public func firstDay(today: PlanDay) -> PlanDay? {
        days.map { today.adding(days: -($0 - 1)) }
    }
}

/// Un point de la moyenne mobile : la moyenne des pesées de la fenêtre se terminant `day`.
public struct WeightTrendPoint: Equatable, Sendable {
    public let day: PlanDay
    public let averageKg: Double

    public init(day: PlanDay, averageKg: Double) {
        self.day = day
        self.averageKg = averageKg
    }
}

/// Tendance du poids, calculée en code (règle n°3 : jamais par l'IA).
public enum WeightTrend {
    /// Largeur de la fenêtre de la moyenne mobile, en jours.
    public static let windowDays = 7

    /// Moyenne mobile : pour chaque jour pesé `d`, moyenne des pesées des jours `[d-6, d]`.
    /// Les jours sans pesée sont ignorés (jamais interpolés). Arrondie à 2 décimales.
    public static func movingAverage(_ weighIns: [WeighIn], windowDays: Int = WeightTrend.windowDays) -> [WeightTrendPoint] {
        let log = WeighInLog.merged(weighIns)
        let window = max(1, windowDays)
        return log.map { current in
            let start = current.day.adding(days: -(window - 1))
            let inWindow = log.filter { $0.day >= start && $0.day <= current.day }
            let average = inWindow.map(\.weightKg).reduce(0, +) / Double(inWindow.count)
            return WeightTrendPoint(day: current.day, averageKg: WeighIn.rounded(average))
        }
    }

    /// Variation depuis la première pesée : dernière − première, en kg (2 décimales).
    /// `nil` avec moins de 2 pesées.
    public static func change(_ weighIns: [WeighIn]) -> Double? {
        let log = WeighInLog.merged(weighIns)
        guard log.count >= 2, let first = log.first, let last = log.last else { return nil }
        return WeighIn.rounded(last.weightKg - first.weightKg)
    }

    /// Pesées de la période se terminant `today` (triées, une par jour).
    public static func filter(_ weighIns: [WeighIn], period: WeightPeriod, today: PlanDay) -> [WeighIn] {
        let log = WeighInLog.merged(weighIns)
        guard let first = period.firstDay(today: today) else { return log }
        return log.filter { $0.day >= first && $0.day <= today }
    }

    /// Points de moyenne mobile de la période. La moyenne est calculée sur tout l'historique : le
    /// premier point de la période tient compte des pesées des jours précédents.
    public static func movingAverage(_ weighIns: [WeighIn], period: WeightPeriod, today: PlanDay) -> [WeightTrendPoint] {
        let points = movingAverage(weighIns)
        guard let first = period.firstDay(today: today) else { return points }
        return points.filter { $0.day >= first && $0.day <= today }
    }
}
