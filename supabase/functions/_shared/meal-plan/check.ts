// Contrôle EN CODE d'un plan de repas proposé par l'IA, avant tout enregistrement.
//
// - Chaque ingrédient est un aliment du catalogue filtré (sinon « aliment inconnu »).
// - Allergènes, régime et aliments refusés sont revérifiés sur chaque ingrédient avec
//   `classify.ts` (double barrière : le catalogue envoyé à l'IA était déjà filtré).
// - Temps de cuisine, période, nombre et types de repas par jour.
// - Totaux recalculés depuis `foods` (même formule que `RecipeNutritionCalculator`) : chaque jour
//   à ± 10 % de la cible et jamais sous le plancher calorique.
// Les messages ne recopient jamais de texte saisi par l'utilisateur.

import { exclusionReasons, ExclusionRules } from "../foods/classify.ts";
import { MealPlanDraft, MealType, PlanRecipe } from "./schema.ts";

export interface CatalogFood {
  readonly id: number;
  readonly name: string;
  readonly aisle: string;
  readonly kcalPer100g: number;
  readonly proteinGPer100g: number;
  readonly carbsGPer100g: number;
  readonly fatGPer100g: number;
}

export interface NutritionValues {
  kcal: number;
  proteinG: number;
  carbsG: number;
  fatG: number;
}

export interface PlanContext {
  /** Premier jour (yyyy-MM-dd). */
  readonly startDate: string;
  readonly days: number;
  readonly mealsPerDay: number;
  readonly maxCookingMinutes: number;
  /** Cible calorique journalière calculée par `targets.ts`. */
  readonly targetKcal: number;
  /** Plancher journalier (`dailyCalorieFloor`) : jamais franchi. */
  readonly floorKcal: number;
  /** Catalogue filtré : seuls ces aliments sont autorisés. */
  readonly foods: ReadonlyMap<number, CatalogFood>;
  /** Table `foods` complète (facultatif) : pour dire POURQUOI un aliment hors catalogue est refusé. */
  readonly allFoods?: ReadonlyMap<number, CatalogFood>;
  readonly rules: ExclusionRules;
}

export type ProblemKind =
  | "structure"
  | "unknown_food"
  | "forbidden_food"
  | "duration"
  | "calories";

export interface Problem {
  readonly kind: ProblemKind;
  readonly message: string;
}

export interface DayTotal {
  readonly date: string;
  readonly values: NutritionValues;
}

export interface CheckResult {
  readonly problems: Problem[];
  /** Totaux par jour (seulement si la structure du plan est valide). */
  readonly dayTotals: DayTotal[];
}

/** Tolérance autour de la cible journalière. */
export const DAILY_TOLERANCE = 0.10;

export const LIMITS = {
  maxRecipes: 40,
  titleMaxLength: 120,
  keyMaxLength: 40,
  servings: { min: 1, max: 12 },
  ingredients: { min: 1, max: 25 },
  quantityG: { max: 2000 },
  steps: { min: 1, max: 20 },
  stepMaxLength: 500,
  timerSeconds: { min: 1, max: 86400 },
  mealServings: { min: 0.25, max: 4 },
} as const;

/** Types de repas attendus chaque jour selon `meals_per_day` (3 à 5). */
export function expectedMealTypes(mealsPerDay: number): MealType[] {
  const base: MealType[] = ["breakfast", "lunch", "dinner"];
  return [...base, ...Array.from({ length: mealsPerDay - 3 }, () => "snack" as MealType)];
}

/** Dates de la période, à partir de `startDate` (yyyy-MM-dd, calcul en UTC). */
export function periodDates(startDate: string, days: number): string[] {
  const start = Date.parse(`${startDate}T00:00:00Z`);
  return Array.from(
    { length: days },
    (_, i) => new Date(start + i * 86_400_000).toISOString().slice(0, 10),
  );
}

/** Valeurs d'une recette entière (grammes uniquement), comme `RecipeNutritionCalculator.values`. */
export function recipeValues(
  recipe: PlanRecipe,
  foods: ReadonlyMap<number, CatalogFood>,
): NutritionValues | null {
  const total: NutritionValues = { kcal: 0, proteinG: 0, carbsG: 0, fatG: 0 };
  for (const ing of recipe.ingredients) {
    const food = foods.get(ing.food_id);
    if (!food || ing.unit !== "g" || !(ing.quantity > 0) || !Number.isFinite(ing.quantity)) {
      return null;
    }
    const ratio = ing.quantity / 100;
    total.kcal += food.kcalPer100g * ratio;
    total.proteinG += food.proteinGPer100g * ratio;
    total.carbsG += food.carbsGPer100g * ratio;
    total.fatG += food.fatGPer100g * ratio;
  }
  return total;
}

/** Totaux de chaque jour : Σ (valeurs de la recette / portions de la recette × portions du repas). */
export function dayTotals(
  draft: MealPlanDraft,
  foods: ReadonlyMap<number, CatalogFood>,
): DayTotal[] | null {
  const perServing = new Map<string, NutritionValues>();
  for (const r of draft.recipes) {
    const v = recipeValues(r, foods);
    if (!v || !(r.servings > 0)) return null;
    perServing.set(r.key, {
      kcal: v.kcal / r.servings,
      proteinG: v.proteinG / r.servings,
      carbsG: v.carbsG / r.servings,
      fatG: v.fatG / r.servings,
    });
  }
  const totals: DayTotal[] = [];
  for (const day of draft.days) {
    const values: NutritionValues = { kcal: 0, proteinG: 0, carbsG: 0, fatG: 0 };
    for (const meal of day.meals) {
      const s = perServing.get(meal.recipe_key);
      if (!s) return null;
      values.kcal += s.kcal * meal.servings;
      values.proteinG += s.proteinG * meal.servings;
      values.carbsG += s.carbsG * meal.servings;
      values.fatG += s.fatG * meal.servings;
    }
    totals.push({ date: day.date, values });
  }
  return totals;
}

/** Bornes journalières : [max(cible − 10 %, plancher), cible + 10 %]. */
export function dailyBounds(ctx: Pick<PlanContext, "targetKcal" | "floorKcal">) {
  return {
    min: Math.max(ctx.targetKcal * (1 - DAILY_TOLERANCE), ctx.floorKcal),
    max: ctx.targetKcal * (1 + DAILY_TOLERANCE),
  };
}

export function checkPlan(draft: MealPlanDraft, ctx: PlanContext): CheckResult {
  const problems: Problem[] = [];
  const add = (kind: ProblemKind, message: string) => problems.push({ kind, message });

  // --- Recettes ---------------------------------------------------------------------------
  const keys = new Set<string>();
  if (draft.recipes.length === 0) add("structure", "Aucune recette.");
  if (draft.recipes.length > LIMITS.maxRecipes) {
    add("structure", `Trop de recettes (${draft.recipes.length}, ${LIMITS.maxRecipes} au plus).`);
  }
  for (const r of draft.recipes) {
    const label = `Recette « ${r.key} »`;
    if (r.key === "" || r.key.length > LIMITS.keyMaxLength) {
      add("structure", "Clé de recette vide ou trop longue.");
    } else if (keys.has(r.key)) {
      add("structure", `${label} : clé en double.`);
    }
    keys.add(r.key);
    problems.push(...checkRecipe(r, ctx));
  }

  // --- Jours et repas ---------------------------------------------------------------------
  const dates = periodDates(ctx.startDate, ctx.days);
  if (draft.days.length !== ctx.days) {
    add(
      "structure",
      `Le plan doit couvrir ${ctx.days} jour(s), il en couvre ${draft.days.length}.`,
    );
  }
  const expected = expectedMealTypes(ctx.mealsPerDay).sort().join(",");
  draft.days.forEach((day, i) => {
    if (day.date !== dates[i]) {
      add("structure", `Jour n°${i + 1} : date ${day.date}, attendu ${dates[i] ?? "aucune"}.`);
    }
    const types = day.meals.map((m) => m.meal_type).sort().join(",");
    if (types !== expected) {
      add(
        "structure",
        `Jour ${day.date} : repas attendus ${expectedMealTypes(ctx.mealsPerDay).join(", ")}.`,
      );
    }
    for (const m of day.meals) {
      if (!keys.has(m.recipe_key)) {
        add("structure", `Jour ${day.date} : recette « ${m.recipe_key} » inconnue.`);
      }
      if (
        !Number.isFinite(m.servings) || m.servings < LIMITS.mealServings.min ||
        m.servings > LIMITS.mealServings.max
      ) {
        add("structure", `Jour ${day.date} : portions du repas hors bornes (0,25 à 4).`);
      }
    }
  });

  // --- Calories (recalculées en code) -----------------------------------------------------
  const blocking = problems.some((p) => p.kind !== "calories" && p.kind !== "duration");
  const totals = blocking ? null : dayTotals(draft, ctx.foods);
  if (totals) {
    const { min, max } = dailyBounds(ctx);
    for (const t of totals) {
      const kcal = Math.round(t.values.kcal);
      if (t.values.kcal < min || t.values.kcal > max) {
        add(
          "calories",
          `Jour ${t.date} : ${kcal} kcal calculées, attendu entre ${Math.ceil(min)} et ${
            Math.floor(max)
          } kcal (cible ${Math.round(ctx.targetKcal)} kcal, jamais sous ${
            Math.round(ctx.floorKcal)
          } kcal).`,
        );
      }
    }
  }
  return { problems, dayTotals: totals ?? [] };
}

/** Contexte d'un contrôle de recette (sous-ensemble de `PlanContext`). */
export type RecipeContext = Pick<PlanContext, "maxCookingMinutes" | "foods" | "allFoods" | "rules">;

/**
 * Contrôle d'UNE recette : titre, portions, durée, ingrédients (catalogue filtré, allergènes,
 * régime, aliments refusés revérifiés avec `classify.ts`), étapes. Utilisé par `checkPlan` et
 * `checkReplacement`.
 */
export function checkRecipe(
  r: PlanRecipe,
  ctx: RecipeContext,
  label = `Recette « ${r.key} »`,
): Problem[] {
  const problems: Problem[] = [];
  const add = (kind: ProblemKind, message: string) => problems.push({ kind, message });
  if (r.title === "" || r.title.length > LIMITS.titleMaxLength) {
    add("structure", `${label} : titre vide ou trop long.`);
  }
  if (!isIntIn(r.servings, LIMITS.servings)) {
    add("structure", `${label} : portions hors bornes (1 à ${LIMITS.servings.max}).`);
  }
  if (!Number.isInteger(r.duration_minutes) || r.duration_minutes < 1) {
    add("structure", `${label} : durée invalide.`);
  } else if (r.duration_minutes > ctx.maxCookingMinutes) {
    add(
      "duration",
      `${label} : ${r.duration_minutes} min, plus que le temps maximum (${ctx.maxCookingMinutes} min).`,
    );
  }
  if (
    r.ingredients.length < LIMITS.ingredients.min || r.ingredients.length > LIMITS.ingredients.max
  ) {
    add("structure", `${label} : nombre d'ingrédients hors bornes.`);
  }
  for (const ing of r.ingredients) {
    if (ing.unit !== "g") add("structure", `${label} : unité autre que « g ».`);
    if (
      !Number.isFinite(ing.quantity) || ing.quantity <= 0 || ing.quantity > LIMITS.quantityG.max
    ) {
      add("structure", `${label} : quantité invalide pour l'aliment ${ing.food_id}.`);
    }
    const food = ctx.foods.get(ing.food_id) ?? ctx.allFoods?.get(ing.food_id);
    if (!food) {
      add("unknown_food", `${label} : aliment ${ing.food_id} inconnu.`);
      continue;
    }
    const reasons = exclusionReasons(food, ctx.rules);
    if (reasons.length === 0 && !ctx.foods.has(food.id)) {
      reasons.push("absent de la liste des aliments autorisés");
    }
    if (reasons.length > 0) {
      add(
        "forbidden_food",
        `${label} : aliment ${food.id} (${food.name}) interdit : ${reasons.join(" ; ")}.`,
      );
    }
  }
  if (r.steps.length < LIMITS.steps.min || r.steps.length > LIMITS.steps.max) {
    add("structure", `${label} : nombre d'étapes hors bornes.`);
  }
  for (const s of r.steps) {
    if (s.text === "" || s.text.length > LIMITS.stepMaxLength) {
      add("structure", `${label} : étape vide ou trop longue.`);
    }
    if (s.timer_seconds !== undefined && !isIntIn(s.timer_seconds, LIMITS.timerSeconds)) {
      add("structure", `${label} : minuteur invalide.`);
    }
  }
  return problems;
}

/** Tolérance autour des calories du repas remplacé (JAF-21). */
export const REPLACEMENT_TOLERANCE = 0.10;

export interface ReplacementContext extends RecipeContext {
  /** Cible calorique journalière calculée par `targets.ts`. */
  readonly targetKcal: number;
  /** Plancher journalier (`dailyCalorieFloor`) : jamais franchi. */
  readonly floorKcal: number;
  /** Calories du repas remplacé (recalculées en code). */
  readonly replacedKcal: number;
  /** Calories des autres repas du même jour (hors repas remplacés et hors repas à remplacer). */
  readonly otherDayKcal: number;
  /** Titres des recettes déjà présentes dans le plan (à ne pas reproposer). */
  readonly planTitles: readonly string[];
}

export interface ReplacementCheck {
  readonly problems: Problem[];
  /** Calories du nouveau repas (si calculables). */
  readonly kcal: number | null;
}

/**
 * Fenêtre calorique autorisée pour le nouveau repas : ± 10 % du repas remplacé, ET de quoi garder
 * le total du jour dans `dailyBounds` (donc jamais sous le plancher). `null` si elle est vide.
 */
export function replacementWindow(ctx: ReplacementContext): { min: number; max: number } | null {
  const day = dailyBounds(ctx);
  const min = Math.max(ctx.replacedKcal * (1 - REPLACEMENT_TOLERANCE), day.min - ctx.otherDayKcal);
  const max = Math.min(ctx.replacedKcal * (1 + REPLACEMENT_TOLERANCE), day.max - ctx.otherDayKcal);
  return min <= max && max > 0 ? { min, max } : null;
}

/** Contrôle EN CODE d'une recette de remplacement et des portions mangées. */
export function checkReplacement(
  recipe: PlanRecipe,
  servings: number,
  ctx: ReplacementContext,
): ReplacementCheck {
  const label = "Recette proposée";
  const problems = checkRecipe(recipe, ctx, label);
  const add = (kind: ProblemKind, message: string) => problems.push({ kind, message });

  if (
    !Number.isFinite(servings) || servings < LIMITS.mealServings.min ||
    servings > LIMITS.mealServings.max
  ) {
    add("structure", `${label} : portions du repas hors bornes (0,25 à 4).`);
  }
  const title = normalizeTitle(recipe.title);
  if (title !== "" && ctx.planTitles.some((t) => normalizeTitle(t) === title)) {
    add("structure", `${label} : cette recette est déjà dans le plan de la semaine.`);
  }

  const blocking = problems.some((p) => p.kind !== "calories" && p.kind !== "duration");
  const values = blocking || !(recipe.servings > 0) ? null : recipeValues(recipe, ctx.foods);
  const kcal = values ? values.kcal / recipe.servings * servings : null;
  if (kcal !== null) {
    const mealMin = ctx.replacedKcal * (1 - REPLACEMENT_TOLERANCE);
    const mealMax = ctx.replacedKcal * (1 + REPLACEMENT_TOLERANCE);
    if (kcal < mealMin || kcal > mealMax) {
      add(
        "calories",
        `${label} : ${Math.round(kcal)} kcal calculées, attendu entre ${Math.ceil(mealMin)} et ${
          Math.floor(mealMax)
        } kcal (± 10 % du repas remplacé).`,
      );
    }
    const { min, max } = dailyBounds(ctx);
    const dayKcal = ctx.otherDayKcal + kcal;
    if (dayKcal < min || dayKcal > max) {
      add(
        "calories",
        `${label} : le jour totaliserait ${Math.round(dayKcal)} kcal, attendu entre ${
          Math.ceil(min)
        } et ${Math.floor(max)} kcal (jamais sous ${Math.round(ctx.floorKcal)} kcal).`,
      );
    }
  }
  return { problems, kcal };
}

/** Titre comparable : minuscules, sans accents, espaces réduits. */
export function normalizeTitle(title: string): string {
  return title
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/\s+/g, " ")
    .trim();
}

function isIntIn(value: number, range: { min: number; max: number }): boolean {
  return Number.isInteger(value) && value >= range.min && value <= range.max;
}
