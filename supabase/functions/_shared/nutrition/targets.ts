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
 * Plancher journalier d'un plan de repas : en perte de poids, jamais sous le métabolisme de base
 * ni sous le plancher du sexe ; sinon le plancher du sexe.
 */
export function dailyCalorieFloor(p: BodyProfile, goal: Goal): number {
  return goal === "loseWeight"
    ? Math.max(basalMetabolicRate(p), minimumCalories(p.sex))
    : minimumCalories(p.sex);
}

/** Calories cibles. En perte de poids, jamais sous le métabolisme de base ni sous le plancher. */
export function targetCalories(p: BodyProfile, goal: Goal, pace: Pace): number {
  const target = totalDailyEnergyExpenditure(p) * (1 + adjustment(goal, pace));
  return goal === "loseWeight" ? Math.max(target, dailyCalorieFloor(p, goal)) : target;
}

/**
 * Cibles complètes. Protéines : 2,0 g/kg en perte, 1,8 g/kg en prise de masse.
 * Lipides : 25 % des calories. Glucides : le reste.
 */
export function targets(p: BodyProfile, goal: Goal, pace: Pace): NutritionTargets {
  const calories = swiftRound(targetCalories(p, goal, pace));
  const proteinPerKg = goal === "loseWeight" ? 2.0 : 1.8;
  const protein = swiftRound(p.weightKg * proteinPerKg);
  const fat = swiftRound(calories * 0.25 / 9);
  const carbs = Math.max(0, swiftRound((calories - protein * 4 - fat * 9) / 4));
  return { calories, proteinG: protein, carbsG: carbs, fatG: fat };
}

/** `Double.rounded()` de Swift : au plus proche, la moitié s'éloignant de zéro. */
export function swiftRound(x: number): number {
  const r = Math.sign(x) * Math.round(Math.abs(x));
  return r === 0 ? 0 : r;
}
