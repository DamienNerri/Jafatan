// Repas d'un plan relus avec le jeton de l'appelant, et leurs calories recalculées EN CODE.
// Partagé par `replace-meal` (JAF-21) et `place-favorite` (JAF-22).

import { CatalogFood, recipeValues } from "./check.ts";

/** Recette d'un repas, avec ses ingrédients (lue avec le jeton de l'appelant). */
export interface MealRecipeRecord {
  title: string;
  servings: number | string;
  recipe_ingredients: { food_id: number; quantity: number | string; unit: string }[];
}

/** Repas d'un plan, avec sa recette. */
export interface PlanMealRecord {
  id: number;
  date: string;
  meal_type: string;
  servings: number | string;
  status: string;
  recipe: MealRecipeRecord | null;
}

/** Calories d'un repas : valeurs de la recette ÷ portions de la recette × portions du repas. */
export function mealKcal(
  meal: PlanMealRecord,
  foods: ReadonlyMap<number, CatalogFood>,
): number | null {
  const r = meal.recipe;
  const recipeServings = Number(r?.servings);
  const servings = Number(meal.servings);
  if (!r || !(recipeServings > 0) || !(servings > 0) || !Number.isFinite(servings)) return null;
  const ingredients = r.recipe_ingredients.map((i) => ({
    food_id: i.food_id,
    quantity: Number(i.quantity),
    unit: i.unit as "g",
  }));
  if (ingredients.length === 0) return null;
  const values = recipeValues(
    {
      key: "",
      title: r.title,
      servings: recipeServings,
      duration_minutes: 1,
      ingredients,
      steps: [],
    },
    foods,
  );
  return values ? values.kcal / recipeServings * servings : null;
}

/** `true` si un repas compte dans le total du jour : ni remplacé ni sauté (JAF-23). */
export function countsInDay(status: string): boolean {
  return status !== "replaced" && status !== "skipped";
}

/**
 * Calories du repas `mealId` et des AUTRES repas du même jour (hors repas remplacés ou sautés),
 * ou `null` si l'une d'elles n'est pas calculable.
 */
export function dayKcalAround(
  planMeals: readonly PlanMealRecord[],
  meal: PlanMealRecord,
  foods: ReadonlyMap<number, CatalogFood>,
): { replacedKcal: number; otherDayKcal: number } | null {
  const replacedKcal = mealKcal(meal, foods);
  let otherDayKcal: number | null = 0;
  for (const m of planMeals) {
    if (m.id === meal.id || m.date !== meal.date || !countsInDay(m.status)) continue;
    const kcal = mealKcal(m, foods);
    otherDayKcal = kcal === null || otherDayKcal === null ? null : otherDayKcal + kcal;
  }
  if (replacedKcal === null || otherDayKcal === null) return null;
  return { replacedKcal, otherDayKcal };
}
