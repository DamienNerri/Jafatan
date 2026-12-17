// Ajustement des portions EN CODE, uniquement pour un écart calorique.
//
// Pour chaque jour : facteur = cible / total calculé, borné à [0,75 ; 1,25] ; les portions de
// chaque repas du jour sont multipliées puis arrondies au quart (0,25 au minimum).
// Un allergène, un aliment inconnu ou refusé n'est JAMAIS « ajusté » : l'appelant ne doit
// appeler cette fonction que si tous les problèmes sont de type « calories », puis recontrôler
// le plan complet avec `checkPlan`.

import { CatalogFood, dayTotals } from "./check.ts";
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
        meals: day.meals.map((m) => ({
          ...m,
          servings: Math.max(
            SERVING_STEP,
            Math.round((m.servings * factor) / SERVING_STEP) * SERVING_STEP,
          ),
        })),
      };
    }),
  };
}
