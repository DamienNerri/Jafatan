// Revalidation côté serveur de `profiles.food_preferences` (jsonb).
//
// La base ne contrôle que `jsonb_typeof = 'object'` : la fonction revalide elle-même le bloc avec
// les mêmes clés et les mêmes bornes que `FoodPreferences.swift` (JafatanCore).
// Tout ou rien : `{}`, bloc absent, valeur d'énumération inconnue, type inattendu ou valeur hors
// bornes → `null` (« non rempli »). Aucune récupération partielle : mieux vaut redemander que
// perdre une allergie en silence.

export const DIETS = ["omnivore", "vegetarian", "vegan", "pescatarian"] as const;
export type Diet = typeof DIETS[number];

/** Les 14 allergènes à déclaration obligatoire (règlement UE n° 1169/2011, annexe II). */
export const ALLERGENS = [
  "gluten",
  "crustaceans",
  "eggs",
  "fish",
  "peanuts",
  "soy",
  "milk",
  "nuts",
  "celery",
  "mustard",
  "sesame",
  "sulphites",
  "lupin",
  "molluscs",
] as const;
export type Allergen = typeof ALLERGENS[number];

export const BUDGETS = ["tight", "normal", "generous"] as const;
export type Budget = typeof BUDGETS[number];

export const MEALS_PER_DAY_RANGE = { min: 3, max: 5 } as const;
export const COOKING_MINUTES_RANGE = { min: 1, max: 240 } as const;
export const MAX_OTHER_INTOLERANCES_LENGTH = 200;
export const MAX_REFUSED_FOOD_LENGTH = 50;
export const MAX_REFUSED_FOODS = 30;

export interface FoodPreferences {
  readonly diet: Diet;
  /** Sans doublon (casse et accents ignorés), sans entrée vide, dans l'ordre de saisie. */
  readonly refusedFoods: readonly string[];
  /** Sans doublon, dans l'ordre réglementaire. */
  readonly allergens: readonly Allergen[];
  readonly otherIntolerances: string;
  readonly maxCookingMinutes: number;
  readonly budget: Budget;
  readonly batchCooking: boolean;
  readonly mealsPerDay: number;
}

/** Préférences validées, ou `null` si le bloc est absent, vide ou illisible. */
export function parseFoodPreferences(raw: unknown): FoodPreferences | null {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) return null;
  const o = raw as Record<string, unknown>;
  if (Object.keys(o).length === 0) return null;

  const diet = o.diet;
  if (!isOneOf(diet, DIETS)) return null;
  const budget = o.budget;
  if (!isOneOf(budget, BUDGETS)) return null;
  const batchCooking = o.batch_cooking;
  if (typeof batchCooking !== "boolean") return null;
  const mealsPerDay = o.meals_per_day;
  if (!isIntIn(mealsPerDay, MEALS_PER_DAY_RANGE)) return null;
  const maxCookingMinutes = o.max_cooking_minutes;
  if (!isIntIn(maxCookingMinutes, COOKING_MINUTES_RANGE)) return null;

  // Champs facultatifs (`decodeIfPresent` côté Swift : absent ou null → valeur par défaut).
  const rawOther = o.other_intolerances ?? "";
  if (typeof rawOther !== "string") return null;
  const otherIntolerances = rawOther.trim();
  if (graphemeCount(otherIntolerances) > MAX_OTHER_INTOLERANCES_LENGTH) return null;

  const rawRefused = o.refused_foods ?? [];
  if (!Array.isArray(rawRefused) || !rawRefused.every((f) => typeof f === "string")) return null;
  const refusedFoods = normalizedFoods(rawRefused as string[]);
  if (refusedFoods.some((f) => graphemeCount(f) > MAX_REFUSED_FOOD_LENGTH)) return null;
  if (refusedFoods.length > MAX_REFUSED_FOODS) return null;

  const rawAllergens = o.allergens ?? [];
  if (!Array.isArray(rawAllergens)) return null;
  if (!rawAllergens.every((a) => isOneOf(a, ALLERGENS))) return null;
  const chosen = new Set(rawAllergens as Allergen[]);
  const allergens = ALLERGENS.filter((a) => chosen.has(a));

  return {
    diet,
    refusedFoods,
    allergens,
    otherIntolerances,
    maxCookingMinutes,
    budget,
    batchCooking,
    mealsPerDay,
  };
}

/** Supprime les espaces autour, les entrées vides et les doublons (casse et accents ignorés). */
export function normalizedFoods(foods: readonly string[]): string[] {
  const seen = new Set<string>();
  const result: string[] = [];
  for (const food of foods) {
    const trimmed = food.trim();
    if (trimmed === "") continue;
    const key = foldText(trimmed);
    if (seen.has(key)) continue;
    seen.add(key);
    result.push(trimmed);
  }
  return result;
}

/** Minuscules, sans accents ni ligatures (œ → oe, æ → ae), espaces simples. */
export function foldText(text: string): string {
  return text
    .replace(/[œŒ]/g, "oe")
    .replace(/[æÆ]/g, "ae")
    .normalize("NFD")
    .replace(/\p{M}/gu, "")
    .toLocaleLowerCase("fr")
    .replace(/\s+/g, " ")
    .trim();
}

function isOneOf<T extends string>(value: unknown, list: readonly T[]): value is T {
  return typeof value === "string" && (list as readonly string[]).includes(value);
}

function isIntIn(value: unknown, range: { min: number; max: number }): value is number {
  return typeof value === "number" && Number.isInteger(value) && value >= range.min &&
    value <= range.max;
}

const segmenter = new Intl.Segmenter("fr", { granularity: "grapheme" });

/** Nombre de caractères perçus (comme `String.count` en Swift). */
export function graphemeCount(text: string): number {
  let n = 0;
  for (const _ of segmenter.segment(text)) n++;
  return n;
}
