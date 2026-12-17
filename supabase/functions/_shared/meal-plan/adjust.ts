// Ajustement des portions EN CODE, uniquement pour un écart calorique.
//
// Pour chaque jour : facteur = cible / total calculé, borné à [0,75 ; 1,25] ; les portions de
// chaque repas du jour sont multipliées puis arrondies au quart (0,25 au minimum). Après
// l'arrondi, chaque repas reste dans [0,75 ; 1,25] × sa portion d'origine : si aucun quart ne
// tombe dans cet intervalle (petite portion), la portion d'origine est gardée.
// Un allergène, un aliment inconnu ou refusé n'est JAMAIS « ajusté » : l'appelant ne doit
// appeler cette fonction que si tous les problèmes sont de type « calories », puis recontrôler
// le plan complet avec `checkPlan`.

import { CatalogFood, dayTotals, LIMITS } from "./check.ts";
import { MealPlanDraft } from "./schema.ts";

export const ADJUST_FACTOR = { min: 0.75, max: 1.25 } as const;
export const SERVING_STEP = 0.25;

export function adjustPortions(
  draft: MealPlanDraft,
  targetKcal: number,
  foods: ReadonlyMap<number, CatalogFood>,
): MealPlanDraft | null {
  const totals = dayTotals(draft, foods);
  if (!totals) return null;
  return {
    recipes: draft.recipes,
    days: draft.days.map((day, i) => {
      const kcal = totals[i].values.kcal;
      if (!(kcal > 0)) return day;
      const factor = Math.min(ADJUST_FACTOR.max, Math.max(ADJUST_FACTOR.min, targetKcal / kcal));
      return {
        date: day.date,
        meals: day.meals.map((m) => ({ ...m, servings: scaleServings(m.servings, factor) })),
      };
    }),
  };
}

/** Portion multipliée par `factor`, arrondie au quart, sans sortir de [0,75 ; 1,25] × `servings`. */
export function scaleServings(servings: number, factor: number): number {
  const eps = 1e-9;
  const lo = servings * ADJUST_FACTOR.min;
  const hi = servings * ADJUST_FACTOR.max;
  let s = Math.max(SERVING_STEP, Math.round((servings * factor) / SERVING_STEP) * SERVING_STEP);
  if (s > hi + eps) s = Math.floor((hi + eps) / SERVING_STEP) * SERVING_STEP;
  if (s < lo - eps) s = Math.ceil((lo - eps) / SERVING_STEP) * SERVING_STEP;
  if (s < SERVING_STEP || s < lo - eps || s > hi + eps) return servings;
  return s;
}

/**
 * Portions d'une recette existante (recette favorite, JAF-22) pour que le repas tombe dans
 * `window` (fenêtre de `replacementWindow` : ± 10 % du repas remplacé et total du jour dans
 * `dailyBounds`, donc jamais sous le plancher). Visée : le milieu de la fenêtre, arrondi au quart,
 * borné à `LIMITS.mealServings` [0,25 ; 4]. Les bornes sont arrondies VERS L'INTÉRIEUR de la
 * fenêtre : le repas n'en sort jamais. `null` si aucun quart de portion n'y tombe.
 * Même règle que `FavoritePlacement.servings` (JafatanCore).
 */
export function servingsForWindow(
  kcalPerServing: number,
  window: { min: number; max: number },
): number | null {
  if (!(kcalPerServing > 0) || !Number.isFinite(kcalPerServing)) return null;
  if (!Number.isFinite(window.min) || !Number.isFinite(window.max)) return null;
  const lo = Math.max(
    LIMITS.mealServings.min,
    Math.ceil(window.min / kcalPerServing / SERVING_STEP) * SERVING_STEP,
  );
  const hi = Math.min(
    LIMITS.mealServings.max,
    Math.floor(window.max / kcalPerServing / SERVING_STEP) * SERVING_STEP,
  );
  if (lo > hi) return null;
  const target = (window.min + window.max) / 2 / kcalPerServing;
  const s = Math.round(target / SERVING_STEP) * SERVING_STEP;
  return Math.min(hi, Math.max(lo, s));
}
