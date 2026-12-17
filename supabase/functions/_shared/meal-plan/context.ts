// Contexte nutritionnel de l'appelant, partagé par `generate-meal-plan` et `replace-meal`.
//
// - Profil (lu avec le jeton de l'appelant) → `BodyProfile`, cibles et plancher calculés en code
//   (`targets.ts`), jamais reçus de l'app ni de l'IA. Les cibles intègrent l'ajustement du bilan
//   hebdomadaire (`calorie_adjustment_kcal`, JAF-30), borné et jamais sous le plancher.
// - Préférences alimentaires revalidées (`parseFoodPreferences`) : absentes ou illisibles → refus
//   `food_preferences_missing`, à renvoyer AVANT tout appel à l'IA.
// - Règles d'exclusion (allergènes cochés et reconnus dans le texte libre, régime, aliments refusés)
//   et catalogue `foods` filtré en code.

import {
  detectAllergens,
  exclusionReasons,
  ExclusionRules,
  freeTextFoodWords,
} from "../foods/classify.ts";
import { Allergen, FoodPreferences, parseFoodPreferences } from "../nutrition/food-preferences.ts";
import {
  ACTIVITY_LEVELS,
  adjustedTargets,
  dailyCalorieFloor,
  Goal,
  GOALS,
  makeBodyProfile,
  NutritionTargets,
  PACES,
  SEXES,
} from "../nutrition/targets.ts";
import { CatalogFood } from "./check.ts";

/** Ligne `profiles` lue par les fonctions (colonnes métier uniquement, sans nom ni e-mail). */
export interface ProfileRecord {
  weight_kg: number | string;
  height_cm: number | string;
  age_years: number | string;
  sex: string;
  activity: string;
  goal: string;
  pace: string;
  food_preferences: unknown;
  /** Ajustement du bilan hebdomadaire (JAF-30) ; absent ou illisible : 0. */
  calorie_adjustment_kcal?: number | string | null;
}

/** Ligne `foods` (les colonnes numeric peuvent arriver en texte). */
export interface FoodRecord {
  id: number;
  name: string;
  aisle: string;
  kcal_per_100g: number | string;
  protein_g_per_100g: number | string;
  carbs_g_per_100g: number | string;
  fat_g_per_100g: number | string;
}

/** Refus à renvoyer tel quel (`{ code, error }`). */
export interface Refusal {
  readonly refusal: true;
  readonly status: number;
  readonly code: string;
  readonly error: string;
}

export interface NutritionContext {
  readonly goal: Goal;
  readonly targets: NutritionTargets;
  readonly floorKcal: number;
  readonly prefs: FoodPreferences;
  /** Allergènes cochés + allergènes reconnus dans le texte libre. */
  readonly allergens: ReadonlySet<Allergen>;
  readonly rules: ExclusionRules;
}

export interface Catalog {
  /** Table `foods` complète (lisible) : pour recalculer et expliquer les refus. */
  readonly allFoods: CatalogFood[];
  /** Aliments autorisés pour l'appelant : seuls ceux-ci sont proposés à l'IA. */
  readonly catalog: CatalogFood[];
}

/** En dessous, le catalogue filtré est trop pauvre pour un plan varié. */
export const MIN_CATALOG_SIZE = 15;

export const CATALOG_TOO_SMALL: Refusal = refusal(
  422,
  "catalog_too_small",
  "Avec tes allergies et aliments refusés, il reste trop peu d'aliments pour un menu varié.",
);

export function refusal(status: number, code: string, error: string): Refusal {
  return { refusal: true, status, code, error };
}

export function isRefusal(value: unknown): value is Refusal {
  return typeof value === "object" && value !== null && (value as Refusal).refusal === true;
}

/** Contexte nutritionnel du profil, ou le refus à renvoyer (sans appel à l'IA). */
export function nutritionContext(profile: ProfileRecord | null): NutritionContext | Refusal {
  if (!profile) {
    return refusal(422, "profile_missing", "Complète ton profil pour générer tes menus.");
  }
  const invalid = refusal(422, "profile_invalid", "Ton profil est incomplet : mets-le à jour.");
  const { sex, activity, goal, pace } = profile;
  if (
    !includes(SEXES, sex) || !includes(ACTIVITY_LEVELS, activity) || !includes(GOALS, goal) ||
    !includes(PACES, pace)
  ) {
    return invalid;
  }
  let bodyProfile;
  try {
    bodyProfile = makeBodyProfile({
      weightKg: Number(profile.weight_kg),
      heightCm: Number(profile.height_cm),
      ageYears: Number(profile.age_years),
      sex,
      activity,
    });
  } catch {
    return invalid;
  }
  const prefs = parseFoodPreferences(profile.food_preferences);
  if (!prefs) {
    return refusal(
      422,
      "food_preferences_missing",
      "Renseigne tes préférences alimentaires pour générer tes menus.",
    );
  }
  // Le texte libre ne peut qu'AJOUTER des exclusions (allergènes reconnus, aliments nommés).
  const allergens = new Set<Allergen>([
    ...prefs.allergens,
    ...detectAllergens(prefs.otherIntolerances),
  ]);
  return {
    goal,
    targets: adjustedTargets(bodyProfile, goal, pace, adjustmentOf(profile)),
    floorKcal: dailyCalorieFloor(bodyProfile, goal),
    prefs,
    allergens,
    rules: {
      diet: prefs.diet,
      allergens,
      refused: [...prefs.refusedFoods, ...freeTextFoodWords(prefs.otherIntolerances)],
    },
  };
}

/** Table `foods` lisible, et catalogue filtré en code pour l'appelant. */
export function filterCatalog(foods: readonly FoodRecord[], rules: ExclusionRules): Catalog {
  const allFoods = foods.map(toCatalogFood).filter((f): f is CatalogFood => f !== null);
  const catalog = allFoods.filter((f) => exclusionReasons(f, rules).length === 0);
  return { allFoods, catalog };
}

export function toCatalogFood(f: FoodRecord): CatalogFood | null {
  const food: CatalogFood = {
    id: f.id,
    name: f.name,
    aisle: f.aisle,
    kcalPer100g: Number(f.kcal_per_100g),
    proteinGPer100g: Number(f.protein_g_per_100g),
    carbsGPer100g: Number(f.carbs_g_per_100g),
    fatGPer100g: Number(f.fat_g_per_100g),
  };
  const values = [food.kcalPer100g, food.proteinGPer100g, food.carbsGPer100g, food.fatGPer100g];
  if (!Number.isInteger(food.id) || typeof food.name !== "string") return null;
  return values.every((v) => Number.isFinite(v) && v >= 0) ? food : null;
}

/** Ajustement lu dans le profil (le bornage à ±300 est fait par `adjustedTargets`). */
function adjustmentOf(profile: ProfileRecord): number {
  const value = Number(profile.calorie_adjustment_kcal ?? 0);
  return Number.isFinite(value) ? value : 0;
}

function includes<T extends string>(list: readonly T[], value: unknown): value is T {
  return typeof value === "string" && (list as readonly string[]).includes(value);
}
