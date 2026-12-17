import Foundation

/// Décision du bilan hebdomadaire (JAF-30). Calculée en code, jamais par l'IA (règle n°3).
public enum WeeklyReviewDecision: String, Codable, CaseIterable, Sendable {
    /// Évolution plus rapide que prévu dans le sens de l'objectif : perte → +100 kcal, prise → −100 kcal.
    case tooFast
    /// Variation de moins de 0,1 kg sur 3 bilans consécutifs : perte → −100 kcal, prise → +100 kcal.
    case stagnation
    /// Tout autre cas (y compris une évolution dans le mauvais sens) : aucun ajustement.
    case none
    /// Pas assez de pesées : aucun ajustement, invitation à se peser (bilan non enregistré).
    case insufficientData
}

/// Un bilan déjà enregistré (table `weekly_reviews`), pour la règle de stagnation et le conseil médical.
public struct PastWeeklyReview: Equatable, Sendable {
    public let goal: Goal
    /// Variation de la tendance mesurée à ce bilan, en kg (`nil` si inconnue).
    public let changeKg: Double?
    public let decision: WeeklyReviewDecision

    public init(goal: Goal, changeKg: Double?, decision: WeeklyReviewDecision) {
        self.goal = goal
        self.changeKg = changeKg
        self.decision = decision
    }
}

/// Résultat complet d'un bilan : tous les chiffres viennent du code.
public struct WeeklyReviewOutcome: Equatable, Sendable {
    public let decision: WeeklyReviewDecision
    /// Moyenne des pesées des 7 derniers jours (aujourd'hui compris), en kg.
    public let trendKg: Double?
    /// Moyenne des pesées des 7 jours précédents, en kg.
    public let previousTrendKg: Double?
    /// `trendKg − previousTrendKg`, en kg (2 décimales).
    public let changeKg: Double?
    /// Vitesse visée, en kg par semaine (négative en perte).
    public let targetWeeklyChangeKg: Double
    /// Au-delà de cette variation (dans le sens de l'objectif), l'évolution est « trop rapide ».
    public let tooFastThresholdKg: Double
    /// Pas réellement appliqué à l'ajustement : −100, 0 ou +100 kcal.
    public let deltaKcal: Int
    public let adjustmentBeforeKcal: Int
    public let adjustmentAfterKcal: Int
    /// Calories cibles avant et après le bilan (au poids `newWeightKg` quand il est connu).
    public let caloriesBeforeKcal: Int
    public let caloriesAfterKcal: Int
    /// Nouveau poids du profil : moyenne des 7 derniers jours, arrondie à 0,1 kg.
    public let newWeightKg: Double?
    /// Un ajustement était prévu mais une borne (plancher, plafond, ±300) l'a empêché.
    public let limitReached: Bool
    /// Le poids évolue dans le sens opposé à l'objectif (au moins 0,1 kg).
    public let wrongDirection: Bool
    /// Perte trop rapide deux bilans de suite : le message conseille d'en parler à un médecin.
    public let adviseDoctor: Bool
}

/// Règles du bilan hebdomadaire (JAF-30), en code et testées. Portage TypeScript identique dans
/// `supabase/functions/_shared/nutrition/weekly-review.ts`.
///
/// - Tendance : moyenne des pesées des 7 derniers jours comparée à celle des 7 jours précédents.
/// - Données minimales : au moins 4 pesées sur 14 jours, dont au moins une dans chaque fenêtre.
/// - « Trop rapide » : variation dans le sens de l'objectif au-delà de
///   min(vitesse maximale ; |vitesse visée| × 1,5) → perte : +100 kcal ; prise : −100 kcal.
/// - « Stagnation » : |variation| < 0,1 kg à ce bilan et aux 2 bilans précédents (même objectif,
///   sans ajustement de stagnation entre-temps) → perte : −100 kcal ; prise : +100 kcal.
/// - Pas de ±100 kcal par bilan, cumul borné à ±300 kcal, plancher jamais franchi
///   (`NutritionCalculator.adjustedCalories`).
public enum WeeklyReview {
    /// Un bilan au plus tous les 7 jours.
    public static let minimumIntervalDays = 7
    /// Largeur de chaque fenêtre de moyenne, en jours.
    public static let windowDays = 7
    /// Nombre minimal de pesées sur les 14 derniers jours.
    public static let minimumWeighIns = 4
    /// En dessous de cette variation (en valeur absolue, kg par semaine), le poids stagne.
    public static let stagnationThresholdKg = 0.1
    /// Nombre de bilans consécutifs en stagnation avant d'ajuster.
    public static let stagnationReviews = 3
    /// « Trop rapide » au-delà de la vitesse visée × 1,5 (ou de la vitesse maximale si plus basse).
    public static let tooFastFactor = 1.5
    /// Pas d'ajustement par bilan, en kcal.
    public static let stepKcal = 100

    /// Premier jour où un nouveau bilan est possible.
    public static func nextReviewDay(after last: PlanDay) -> PlanDay {
        last.adding(days: minimumIntervalDays)
    }

    /// Un bilan est-il possible aujourd'hui ? Oui sans bilan précédent ou 7 jours après le dernier.
    public static func canReview(lastReview: PlanDay?, today: PlanDay) -> Bool {
        guard let lastReview else { return true }
        return today >= nextReviewDay(after: lastReview)
    }

    /// Moyennes des deux fenêtres de 7 jours se terminant `today` et `today − 7`, arrondies à
    /// 2 décimales. `nil` si les données sont insuffisantes.
    public static func windowAverages(_ weighIns: [WeighIn], today: PlanDay) -> (current: Double, previous: Double)? {
        let log = WeighInLog.merged(weighIns)
        let currentStart = today.adding(days: -(windowDays - 1))
        let previousEnd = today.adding(days: -windowDays)
        let previousStart = today.adding(days: -(2 * windowDays - 1))
        let current = log.filter { $0.day >= currentStart && $0.day <= today }
        let previous = log.filter { $0.day >= previousStart && $0.day <= previousEnd }
        guard current.count + previous.count >= minimumWeighIns, !current.isEmpty, !previous.isEmpty else {
            return nil
        }
        return (average(current), average(previous))
    }

    /// Seuil « trop rapide », en kg par semaine (valeur positive).
    public static func tooFastThresholdKg(_ body: BodyProfile, goal: Goal, pace: Pace) -> Double {
        let target = abs(NutritionCalculator.targetWeeklyChangeKg(body, goal: goal, pace: pace))
        return min(NutritionCalculator.maxWeeklyChangeKg(body, goal: goal), target * tooFastFactor)
    }

    static func isStagnant(_ changeKg: Double?) -> Bool {
        guard let changeKg else { return false }
        return abs(changeKg) < stagnationThresholdKg
    }

    /// Calcule le bilan. `previousReviews` : bilans enregistrés, du plus récent au plus ancien.
    public static func evaluate(
        body: BodyProfile,
        goal: Goal,
        pace: Pace,
        adjustmentKcal: Int,
        weighIns: [WeighIn],
        today: PlanDay,
        previousReviews: [PastWeeklyReview]
    ) -> WeeklyReviewOutcome {
        let before = NutritionCalculator.clampedAdjustment(adjustmentKcal)

        guard let averages = windowAverages(weighIns, today: today) else {
            let calories = roundedCalories(body, goal: goal, pace: pace, adjustmentKcal: before)
            return WeeklyReviewOutcome(
                decision: .insufficientData,
                trendKg: nil,
                previousTrendKg: nil,
                changeKg: nil,
                targetWeeklyChangeKg: NutritionCalculator.targetWeeklyChangeKg(body, goal: goal, pace: pace),
                tooFastThresholdKg: tooFastThresholdKg(body, goal: goal, pace: pace),
                deltaKcal: 0,
                adjustmentBeforeKcal: before,
                adjustmentAfterKcal: before,
                caloriesBeforeKcal: calories,
                caloriesAfterKcal: calories,
                newWeightKg: nil,
                limitReached: false,
                wrongDirection: false,
                adviseDoctor: false
            )
        }

        // Le profil passe au poids de la tendance : BMR, plancher et vitesses restent justes.
        let newWeightKg = (averages.current * 10).rounded() / 10
        let reviewBody = (try? BodyProfile(
            weightKg: newWeightKg,
            heightCm: body.heightCm,
            ageYears: body.ageYears,
            sex: body.sex,
            activity: body.activity
        )) ?? body

        let change = WeighIn.rounded(averages.current - averages.previous)
        let threshold = tooFastThresholdKg(reviewBody, goal: goal, pace: pace)
        let towardGoal = goal == .loseWeight ? change < 0 : change > 0

        let decision: WeeklyReviewDecision
        let step: Int
        if towardGoal && abs(change) > threshold {
            decision = .tooFast
            step = goal == .loseWeight ? stepKcal : -stepKcal
        } else if isStagnant(change) && previousStagnation(previousReviews, goal: goal) {
            decision = .stagnation
            step = goal == .loseWeight ? -stepKcal : stepKcal
        } else {
            decision = .none
            step = 0
        }

        let caloriesBefore = roundedCalories(reviewBody, goal: goal, pace: pace, adjustmentKcal: before)
        var after = NutritionCalculator.clampedAdjustment(before + step)
        var caloriesAfter = roundedCalories(reviewBody, goal: goal, pace: pace, adjustmentKcal: after)
        var limitReached = false
        if step != 0 && (after == before || caloriesAfter == caloriesBefore) {
            // Plancher, plafond ou cumul maximal atteint : rien ne bouge.
            limitReached = true
            after = before
            caloriesAfter = caloriesBefore
        }

        // Conseil médical (ajouté en code au message) : perte trop rapide alors que les calories ne
        // peuvent plus remonter, ou perte trop rapide deux bilans de suite.
        let previous = previousReviews.first
        let previousTooFast = previous?.goal == .loseWeight && previous?.decision == .tooFast
        let adviseDoctor = goal == .loseWeight && decision == .tooFast
            && (limitReached || previousTooFast)

        return WeeklyReviewOutcome(
            decision: decision,
            trendKg: averages.current,
            previousTrendKg: averages.previous,
            changeKg: change,
            targetWeeklyChangeKg: NutritionCalculator.targetWeeklyChangeKg(reviewBody, goal: goal, pace: pace),
            tooFastThresholdKg: threshold,
            deltaKcal: after - before,
            adjustmentBeforeKcal: before,
            adjustmentAfterKcal: after,
            caloriesBeforeKcal: caloriesBefore,
            caloriesAfterKcal: caloriesAfter,
            newWeightKg: newWeightKg,
            limitReached: limitReached,
            wrongDirection: !towardGoal && abs(change) >= stagnationThresholdKg,
            adviseDoctor: adviseDoctor
        )
    }

    /// Les 2 bilans précédents stagnaient (même objectif) sans ajustement de stagnation entre-temps :
    /// avec celui-ci, cela fait 3 bilans consécutifs. Consécutifs en bilans, pas forcément en
    /// semaines : les bilans « données insuffisantes » ne sont pas enregistrés, donc deux bilans
    /// enregistrés peuvent être espacés de plus de 7 jours.
    static func previousStagnation(_ previousReviews: [PastWeeklyReview], goal: Goal) -> Bool {
        let needed = stagnationReviews - 1
        let recent = previousReviews.prefix(needed)
        guard recent.count == needed else { return false }
        return recent.allSatisfy { $0.goal == goal && isStagnant($0.changeKg) && $0.decision != .stagnation }
    }

    static func roundedCalories(_ body: BodyProfile, goal: Goal, pace: Pace, adjustmentKcal: Int) -> Int {
        Int(NutritionCalculator.adjustedCalories(body, goal: goal, pace: pace, adjustmentKcal: adjustmentKcal).rounded())
    }

    private static func average(_ weighIns: [WeighIn]) -> Double {
        WeighIn.rounded(weighIns.map(\.weightKg).reduce(0, +) / Double(weighIns.count))
    }
}

/// Réponse de la fonction serveur `weekly-review`, affichée par l'app.
public struct WeeklyReviewSummary: Codable, Equatable, Sendable {
    public let decision: WeeklyReviewDecision
    /// Jour du bilan ; `nil` quand il n'est pas enregistré (données insuffisantes).
    public let reviewedOn: PlanDay?
    public let changeKg: Double?
    public let deltaKcal: Int
    public let adjustmentKcal: Int
    public let caloriesKcal: Int
    public let message: String

    public init(
        decision: WeeklyReviewDecision,
        reviewedOn: PlanDay?,
        changeKg: Double?,
        deltaKcal: Int,
        adjustmentKcal: Int,
        caloriesKcal: Int,
        message: String
    ) {
        self.decision = decision
        self.reviewedOn = reviewedOn
        self.changeKg = changeKg
        self.deltaKcal = deltaKcal
        self.adjustmentKcal = NutritionCalculator.clampedAdjustment(adjustmentKcal)
        self.caloriesKcal = caloriesKcal
        self.message = message
    }

    enum CodingKeys: String, CodingKey {
        case decision
        case reviewedOn = "reviewed_on"
        case changeKg = "change_kg"
        case deltaKcal = "delta_kcal"
        case adjustmentKcal = "adjustment_kcal"
        case caloriesKcal = "calories_kcal"
        case message
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            decision: try container.decode(WeeklyReviewDecision.self, forKey: .decision),
            reviewedOn: try container.decodeIfPresent(PlanDay.self, forKey: .reviewedOn),
            changeKg: try container.decodeIfPresent(Double.self, forKey: .changeKg),
            deltaKcal: try container.decode(Int.self, forKey: .deltaKcal),
            adjustmentKcal: try container.decode(Int.self, forKey: .adjustmentKcal),
            caloriesKcal: try container.decode(Int.self, forKey: .caloriesKcal),
            message: try container.decode(String.self, forKey: .message)
        )
    }
}

/// Ligne de `weekly_reviews` lue par l'app (jour du dernier bilan seulement).
public struct WeeklyReviewRow: Codable, Equatable, Sendable {
    public let reviewedOn: PlanDay

    public init(reviewedOn: PlanDay) {
        self.reviewedOn = reviewedOn
    }

    enum CodingKeys: String, CodingKey {
        case reviewedOn = "reviewed_on"
    }
}
