// Portage TypeScript de `NutritionCalculator` et des bornes de `BodyProfile` (JafatanCore).
//
// Les calculs nutritionnels sont faits en code, jamais par l'IA (règle n°3 de CLAUDE.md).
// Ce fichier doit donner EXACTEMENT les mêmes nombres que JafatanCore : mêmes formules, mêmes
// planchers, mêmes arrondis. `targets_test.ts` reprend les cas de `NutritionCalculatorTests.swift`.
// Garde-fous santé : ne jamais abaisser les planchers ni élargir les vitesses sans ticket validé
// par Damien.

export const SEXES = ["male", "female"] as const;
export type Sex = typeof SEXES[number];

export const GOALS = ["loseWeight", "gainMass"] as const;
export type Goal = typeof GOALS[number];

export const PACES = ["slow", "moderate", "fast"] as const;
export type Pace = typeof PACES[number];

export const ACTIVITY_LEVELS = ["sedentary", "light", "moderate", "active", "veryActive"] as const;
export type ActivityLevel = typeof ACTIVITY_LEVELS[number];

/** Facteur multiplicateur du métabolisme de base (`ActivityLevel.factor`). */
export const ACTIVITY_FACTORS: Readonly<Record<ActivityLevel, number>> = {
  sedentary: 1.2,
  light: 1.375,
  moderate: 1.55,
  active: 1.725,
  veryActive: 1.9,
};

/** Bornes de `BodyProfile` (garde-fou contre les saisies absurdes ; adultes uniquement). */
export const WEIGHT_RANGE_KG = { min: 30, max: 300 } as const;
export const HEIGHT_RANGE_CM = { min: 120, max: 230 } as const;
export const AGE_RANGE_YEARS = { min: 18, max: 100 } as const;

export interface BodyProfile {
  readonly weightKg: number;
  readonly heightCm: number;
  readonly ageYears: number;
  readonly sex: Sex;
  readonly activity: ActivityLevel;
}

export interface NutritionTargets {
  readonly calories: number;
  readonly proteinG: number;
  readonly carbsG: number;
  readonly fatG: number;
}

export class BodyProfileError extends Error {
  constructor(readonly reason: "weightOutOfRange" | "heightOutOfRange" | "ageOutOfRange") {
    super(`Profil physique invalide : ${reason}`);
    this.name = "BodyProfileError";
  }
}

/** Construit un profil en repassant par les bornes de `BodyProfile`. */
export function makeBodyProfile(input: BodyProfile): BodyProfile {
  const { weightKg, heightCm, ageYears } = input;
  if (!inRange(weightKg, WEIGHT_RANGE_KG)) throw new BodyProfileError("weightOutOfRange");
  if (!inRange(heightCm, HEIGHT_RANGE_CM)) throw new BodyProfileError("heightOutOfRange");
  if (!Number.isInteger(ageYears) || !inRange(ageYears, AGE_RANGE_YEARS)) {
    throw new BodyProfileError("ageOutOfRange");
  }
  return { ...input };
}

function inRange(value: number, range: { min: number; max: number }): boolean {
  return typeof value === "number" && Number.isFinite(value) && value >= range.min &&
    value <= range.max;
}

// --- Garde-fous santé (ne pas abaisser sans ticket validé par Damien) ---------------------

/** Plancher calorique absolu par sexe, en kcal par jour. */
export function minimumCalories(sex: Sex): number {
  return sex === "male" ? 1500 : 1200;
}

/** Perte : déficit de 10 à 20 %. Prise de masse : surplus de 5 à 15 %. */
export function adjustment(goal: Goal, pace: Pace): number {
  if (goal === "loseWeight") {
    return pace === "slow" ? -0.10 : pace === "moderate" ? -0.15 : -0.20;
  }
  return pace === "slow" ? 0.05 : pace === "moderate" ? 0.10 : 0.15;
}

// --- Calculs ---------------------------------------------------------------------------------

/** Métabolisme de base (Mifflin-St Jeor), en kcal par jour. */
export function basalMetabolicRate(p: BodyProfile): number {
  const base = 10 * p.weightKg + 6.25 * p.heightCm - 5 * p.ageYears;
  return p.sex === "male" ? base + 5 : base - 161;
}

/** Dépense énergétique quotidienne totale, en kcal par jour. */
export function totalDailyEnergyExpenditure(p: BodyProfile): number {
  return basalMetabolicRate(p) * ACTIVITY_FACTORS[p.activity];
}

/**
 * Plancher journalier d'un plan de repas : le plancher du sexe, quel que soit l'objectif. Le
 * métabolisme de base n'est plus un plancher (validé par Damien, JAF-48).
 */
export function dailyCalorieFloor(p: BodyProfile, _goal: Goal): number {
  return minimumCalories(p.sex);
}

/** Calories cibles. En perte de poids, jamais sous le plancher du sexe. */
export function targetCalories(p: BodyProfile, goal: Goal, pace: Pace): number {
  const target = totalDailyEnergyExpenditure(p) * (1 + adjustment(goal, pace));
  return goal === "loseWeight" ? Math.max(target, dailyCalorieFloor(p, goal)) : target;
}

/**
 * Cibles complètes. Protéines : 2,0 g/kg en perte, 1,8 g/kg en prise de masse, sur
 * `proteinReferenceWeightKg`. Lipides : 25 % des calories. Glucides : le reste.
 */
export function targets(p: BodyProfile, goal: Goal, pace: Pace): NutritionTargets {
  return macros(swiftRound(targetCalories(p, goal, pace)), p, goal);
}

/** IMC au-delà duquel le poids ne compte plus dans la cible de protéines. */
export const PROTEIN_REFERENCE_BMI = 25;

/** Poids de référence des protéines : le poids réel, plafonné à celui d'un IMC de 25 (JAF-48). */
export function proteinReferenceWeightKg(p: BodyProfile): number {
  const heightM = p.heightCm / 100;
  return Math.min(p.weightKg, PROTEIN_REFERENCE_BMI * heightM * heightM);
}

/** Macros pour des calories déjà arrondies. */
function macros(calories: number, p: BodyProfile, goal: Goal): NutritionTargets {
  const proteinPerKg = goal === "loseWeight" ? 2.0 : 1.8;
  const protein = swiftRound(proteinReferenceWeightKg(p) * proteinPerKg);
  const fat = swiftRound(calories * 0.25 / 9);
  const carbs = Math.max(0, swiftRound((calories - protein * 4 - fat * 9) / 4));
  return { calories, proteinG: protein, carbsG: carbs, fatG: fat };
}

// --- Ajustement du bilan hebdomadaire (JAF-30) -----------------------------------------------
// Garde-fous AJOUTÉS (aucun garde-fou existant n'est modifié). Même code que
// `NutritionCalculator` (JafatanCore) : le plancher (`dailyCalorieFloor`) gagne toujours.

/** Perte maximale acceptée : 1 % du poids par semaine. */
export const MAX_WEEKLY_LOSS_RATIO = 0.01;
/** Prise maximale acceptée : 0,5 % du poids par semaine. */
export const MAX_WEEKLY_GAIN_RATIO = 0.005;
/** Énergie d'un kilo de poids corporel, en kcal. */
export const KCAL_PER_KG = 7700;
/** Ajustement cumulé maximal, en kcal par jour (dans les deux sens). */
export const MAX_CALORIE_ADJUSTMENT_KCAL = 300;
/** En prise de masse, les calories ajustées ne dépassent jamais la dépense × 1,15. */
export const MAX_GAIN_CALORIES_FACTOR = 1.15;

/** Vitesse visée, en kg par semaine (négative en perte) : (cible − dépense) × 7 / 7700. */
export function targetWeeklyChangeKg(p: BodyProfile, goal: Goal, pace: Pace): number {
  return (targetCalories(p, goal, pace) - totalDailyEnergyExpenditure(p)) * 7 / KCAL_PER_KG;
}

/** Vitesse maximale acceptée (kg/semaine, positive) : 1 % du poids en perte, 0,5 % en prise. */
export function maxWeeklyChangeKg(p: BodyProfile, goal: Goal): number {
  return goal === "loseWeight"
    ? p.weightKg * MAX_WEEKLY_LOSS_RATIO
    : p.weightKg * MAX_WEEKLY_GAIN_RATIO;
}

/** Ajustement ramené dans [−300 ; +300] kcal (valeur illisible → 0). */
export function clampedAdjustment(kcal: number): number {
  if (typeof kcal !== "number" || !Number.isFinite(kcal)) return 0;
  const k = Math.trunc(kcal);
  return Math.min(Math.max(k, -MAX_CALORIE_ADJUSTMENT_KCAL), MAX_CALORIE_ADJUSTMENT_KCAL) || 0;
}

/**
 * Calories cibles avec l'ajustement du bilan. Ajustement nul : exactement `targetCalories`.
 * Sinon : cible + ajustement (borné à ±300), jamais au-dessus de la dépense en perte ni de la
 * dépense × 1,15 en prise, et JAMAIS sous `dailyCalorieFloor`.
 */
export function adjustedCalories(
  p: BodyProfile,
  goal: Goal,
  pace: Pace,
  adjustmentKcal: number,
): number {
  const base = targetCalories(p, goal, pace);
  const adj = clampedAdjustment(adjustmentKcal);
  if (adj === 0) return base;
  const tdee = totalDailyEnergyExpenditure(p);
  const ceiling = goal === "loseWeight" ? tdee : tdee * MAX_GAIN_CALORIES_FACTOR;
  return Math.max(Math.min(base + adj, ceiling), dailyCalorieFloor(p, goal));
}

/** Cibles complètes avec l'ajustement du bilan (mêmes macros que `targets`). */
export function adjustedTargets(
  p: BodyProfile,
  goal: Goal,
  pace: Pace,
  adjustmentKcal: number,
): NutritionTargets {
  return macros(swiftRound(adjustedCalories(p, goal, pace, adjustmentKcal)), p, goal);
}

/** `Double.rounded()` de Swift : au plus proche, la moitié s'éloignant de zéro. */
export function swiftRound(x: number): number {
  const r = Math.sign(x) * Math.round(Math.abs(x));
  return r === 0 ? 0 : r;
}
