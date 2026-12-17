// JAF-30 : le contexte nutritionnel des menus applique l'ajustement du bilan hebdomadaire.
import { assertEquals } from "../ai/assert.ts";
import { isRefusal, NutritionContext, nutritionContext, ProfileRecord } from "./context.ts";

const PREFS = {
  diet: "omnivore",
  refused_foods: [],
  allergens: [],
  other_intolerances: "",
  max_cooking_minutes: 30,
  budget: "normal",
  batch_cooking: false,
  meals_per_day: 3,
};

// Homme, 80 kg, 180 cm, 30 ans, activité modérée, perte modérée : cible 2345 kcal,
// plancher 1780 kcal (métabolisme de base).
function profileRow(extra: Partial<ProfileRecord> = {}): ProfileRecord {
  return {
    weight_kg: "80.00",
    height_cm: "180.0",
    age_years: 30,
    sex: "male",
    activity: "moderate",
    goal: "loseWeight",
    pace: "moderate",
    food_preferences: PREFS,
    ...extra,
  };
}

function context(extra: Partial<ProfileRecord> = {}): NutritionContext {
  const ctx = nutritionContext(profileRow(extra));
  if (isRefusal(ctx)) throw new Error(ctx.code);
  return ctx;
}

Deno.test("sans ajustement (colonne absente ou 0) : cibles inchangées", () => {
  assertEquals(context().targets.calories, 2345);
  assertEquals(context({ calorie_adjustment_kcal: 0 }).targets.calories, 2345);
  assertEquals(context({ calorie_adjustment_kcal: null }).targets.calories, 2345);
  assertEquals(context({ calorie_adjustment_kcal: "abc" }).targets.calories, 2345);
});

Deno.test("ajustement du bilan appliqué aux cibles du prochain plan", () => {
  assertEquals(context({ calorie_adjustment_kcal: 100 }).targets.calories, 2445);
  assertEquals(context({ calorie_adjustment_kcal: "-200" }).targets.calories, 2145);
});

Deno.test("ajustement borné à ±300 et plancher inchangé", () => {
  const ctx = context({ calorie_adjustment_kcal: -5000 });
  assertEquals(ctx.targets.calories, 2045);
  assertEquals(ctx.floorKcal, 1780);
});
