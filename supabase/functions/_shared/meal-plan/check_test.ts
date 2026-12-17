import { assertEquals } from "../ai/assert.ts";
import { ExclusionRules } from "../foods/classify.ts";
import { adjustPortions, scaleServings } from "./adjust.ts";
import {
  CatalogFood,
  checkPlan,
  checkReplacement,
  dailyBounds,
  dayTotals,
  expectedMealTypes,
  normalizeTitle,
  periodDates,
  PlanContext,
  ReplacementContext,
  replacementWindow,
} from "./check.ts";
import { MealPlanDraft, normalizeDraft } from "./schema.ts";

const RIZ: CatalogFood = {
  id: 9100,
  name: "Riz blanc, cru",
  aisle: "grocery",
  kcalPer100g: 352,
  proteinGPer100g: 7.04,
  carbsGPer100g: 78,
  fatGPer100g: 0.91,
};
const POULET: CatalogFood = {
  id: 36017,
  name: "Poulet, filet, sans peau, cru",
  aisle: "meatFish",
  kcalPer100g: 110,
  proteinGPer100g: 23.4,
  carbsGPer100g: 0,
  fatGPer100g: 1.5,
};
const FOODS = new Map([[RIZ.id, RIZ], [POULET.id, POULET]]);
const RULES: ExclusionRules = { diet: "omnivore", allergens: new Set(), refused: [] };

// Recette de 2 portions : 200 g de riz (704 kcal) + 300 g de poulet (330 kcal) = 1034 kcal.
function draft(servings: number[]): MealPlanDraft {
  return {
    recipes: [{
      key: "r",
      title: "Riz au poulet",
      servings: 2,
      duration_minutes: 25,
      ingredients: [
        { food_id: 9100, quantity: 200, unit: "g" },
        { food_id: 36017, quantity: 300, unit: "g" },
      ],
      steps: [{ text: "Cuis le riz.", timer_seconds: 720 }],
    }],
    days: [{
      date: "2026-12-31",
      meals: [
        { meal_type: "breakfast", recipe_key: "r", servings: servings[0] },
        { meal_type: "lunch", recipe_key: "r", servings: servings[1] },
        { meal_type: "dinner", recipe_key: "r", servings: servings[2] },
      ],
    }],
  };
}

const CTX: PlanContext = {
  startDate: "2026-12-31",
  days: 1,
  mealsPerDay: 3,
  maxCookingMinutes: 30,
  targetKcal: 2000,
  floorKcal: 1500,
  foods: FOODS,
  rules: RULES,
};

Deno.test("types de repas attendus selon meals_per_day", () => {
  assertEquals(expectedMealTypes(3), ["breakfast", "lunch", "dinner"]);
  assertEquals(expectedMealTypes(5), ["breakfast", "lunch", "dinner", "snack", "snack"]);
});

Deno.test("dates de la période : passage d'année", () => {
  assertEquals(periodDates("2026-12-30", 3), ["2026-12-30", "2026-12-31", "2027-01-01"]);
});

Deno.test("totaux du jour : même formule que RecipeNutritionCalculator (par portion × portions)", () => {
  const t = dayTotals(draft([1, 1, 2]), FOODS)!;
  // 1034 / 2 = 517 kcal par portion ; 4 portions = 2068 kcal.
  assertEquals(Math.round(t[0].values.kcal * 100) / 100, 2068);
  assertEquals(Math.round(t[0].values.proteinG * 100) / 100, (14.08 + 70.2) / 2 * 4);
});

Deno.test("bornes : ± 10 % de la cible, jamais sous le plancher", () => {
  assertEquals(dailyBounds({ targetKcal: 2000, floorKcal: 1500 }), { min: 1800, max: 2200 });
  // Plancher au-dessus de cible − 10 % (perte de poids, BMR élevé) : le plancher l'emporte.
  assertEquals(dailyBounds({ targetKcal: 1800, floorKcal: 1780 }).min, 1780);
});

Deno.test("plan conforme : aucun problème", () => {
  assertEquals(checkPlan(draft([1, 1, 2]), CTX).problems, []);
});

Deno.test("jour sous la cible : problème calorique", () => {
  const r = checkPlan(draft([1, 1, 1]), CTX); // 1551 kcal
  assertEquals(r.problems.map((p) => p.kind), ["calories"]);
});

Deno.test("jour au-dessus du plancher mais sous cible − 10 % : refusé", () => {
  const r = checkPlan(draft([1, 1, 1.25]), { ...CTX, floorKcal: 1200 }); // 1680 < 1800
  assertEquals(r.problems.map((p) => p.kind), ["calories"]);
});

Deno.test("ajustement : facteur borné à 1,25, portions au quart, recontrôle", () => {
  const low = draft([1, 1, 1]); // 1551 kcal → facteur 1,29 borné à 1,25
  const adjusted = adjustPortions(low, 2000, FOODS)!;
  assertEquals(adjusted.days[0].meals.map((m) => m.servings), [1.25, 1.25, 1.25]);
  assertEquals(checkPlan(adjusted, CTX).problems, []); // 1938,75 kcal
});

Deno.test("ajustement : ne peut jamais franchir le plancher (facteur borné)", () => {
  const veryLow = draft([0.5, 0.5, 0.5]); // 775,5 kcal
  const adjusted = adjustPortions(veryLow, 2000, FOODS)!;
  const r = checkPlan(adjusted, CTX);
  assertEquals(r.problems.map((p) => p.kind), ["calories"]);
});

Deno.test("ajustement : portions jamais sous 0,25", () => {
  const adjusted = adjustPortions(draft([0.25, 0.25, 4]), 100, FOODS)!;
  assertEquals(adjusted.days[0].meals.map((m) => m.servings), [0.25, 0.25, 3]);
});

Deno.test("normalisation : quantités et portions arrondies comme les colonnes numeric", () => {
  const d = draft([1.333, 1, 1]);
  d.recipes[0].ingredients[0].quantity = 150.456;
  d.recipes[0].title = "  Riz  ";
  const n = normalizeDraft(d);
  assertEquals(n.recipes[0].ingredients[0].quantity, 150.46);
  assertEquals(n.days[0].meals[0].servings, 1.33);
  assertEquals(n.recipes[0].title, "Riz");
});

Deno.test("structure : clé en double, unité, minuteur, portions et types de repas contrôlés", () => {
  const d = draft([1, 1, 2]);
  d.recipes.push({ ...d.recipes[0] });
  d.recipes[0].steps = [{ text: "x", timer_seconds: 0 }];
  d.recipes[0].ingredients[0] = { food_id: 9100, quantity: 0, unit: "g" };
  d.days[0].meals[2] = { meal_type: "snack", recipe_key: "absente", servings: 5 };
  const messages = checkPlan(d, CTX).problems.map((p) => p.message).join("\n");
  for (
    const fragment of [
      "clé en double",
      "minuteur invalide",
      "quantité invalide",
      "repas attendus",
      "recette « absente » inconnue",
      "portions du repas hors bornes",
    ]
  ) {
    assertEquals(messages.includes(fragment), true, `« ${fragment} » attendu dans :\n${messages}`);
  }
});

Deno.test("aliment hors catalogue mais présent dans foods : motif d'exclusion donné", () => {
  const comte: CatalogFood = { ...RIZ, id: 12110, name: "Comté", aisle: "dairyEggs" };
  const d = draft([1, 1, 2]);
  d.recipes[0].ingredients.push({ food_id: 12110, quantity: 20, unit: "g" });
  const r = checkPlan(d, {
    ...CTX,
    rules: { ...RULES, allergens: new Set(["milk"]) },
    allFoods: new Map([...FOODS, [12110, comte]]),
  });
  assertEquals(r.problems[0].kind, "forbidden_food");
  assertEquals(r.problems[0].message.includes("allergène exclu (milk)"), true);
});

Deno.test("ajustement : après l'arrondi, chaque repas reste dans 0,75–1,25 × sa portion", () => {
  // 0,5 × 1,25 = 0,625 → arrondi au quart 0,75 (× 1,5) : ramené à 0,5.
  assertEquals(scaleServings(0.5, 1.25), 0.5);
  // 0,5 × 0,75 = 0,375 → arrondi 0,5 : dans l'intervalle [0,375 ; 0,625].
  assertEquals(scaleServings(0.5, 0.75), 0.5);
  // 2 × 1,25 = 2,5 ; 2 × 0,75 = 1,5 : quarts exacts.
  assertEquals(scaleServings(2, 1.25), 2.5);
  assertEquals(scaleServings(2, 0.75), 1.5);
  // Aucun quart dans [0,1875 ; 0,3125] sauf 0,25 : gardé.
  assertEquals(scaleServings(0.25, 0.75), 0.25);
  for (const s of [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2, 3, 4]) {
    for (const f of [0.75, 0.8, 0.9, 1, 1.1, 1.2, 1.25]) {
      const r = scaleServings(s, f);
      assertEquals(r >= s * 0.75 - 1e-9 && r <= s * 1.25 + 1e-9, true, `${s} × ${f} → ${r}`);
      assertEquals(r >= 0.25, true);
    }
  }
});

// --- Remplacement d'un repas (JAF-21) --------------------------------------------------------

const REPLACEMENT_CTX: ReplacementContext = {
  maxCookingMinutes: 30,
  foods: FOODS,
  rules: RULES,
  targetKcal: 2000,
  floorKcal: 1500,
  replacedKcal: 600,
  otherDayKcal: 1400,
  planTitles: ["Poêlée de légumes", "Riz au poulet"],
};

function replacementRecipe(rizG: number, title = "Bol de riz et poulet grillé") {
  return {
    key: "remplacement",
    title,
    servings: 1,
    duration_minutes: 20,
    ingredients: [
      { food_id: 9100, quantity: rizG, unit: "g" as const },
      { food_id: 36017, quantity: 200, unit: "g" as const },
    ],
    steps: [{ text: "Cuis le riz." }],
  };
}

Deno.test("replacementWindow : ± 10 % du repas ET total du jour dans les bornes", () => {
  // ± 10 % : [540 ; 660] ; jour [1800 ; 2200] − 1400 → [400 ; 800].
  assertEquals(replacementWindow(REPLACEMENT_CTX), { min: 540, max: 660 });
  // Autres repas à 1300 : le jour impose au moins 500, le repas au moins 540.
  const low = replacementWindow({ ...REPLACEMENT_CTX, otherDayKcal: 1300 });
  assertEquals(low?.min, 540);
  // Autres repas à 1250 : il faudrait 550 kcal au moins pour rester dans les bornes du jour.
  assertEquals(replacementWindow({ ...REPLACEMENT_CTX, otherDayKcal: 1250 })?.min, 550);
  // Plancher au-dessus de la cible − 10 % : il fixe la borne basse du jour.
  const floor = replacementWindow({ ...REPLACEMENT_CTX, floorKcal: 1900 });
  assertEquals(floor, { min: 540, max: 660 });
  assertEquals(
    replacementWindow({ ...REPLACEMENT_CTX, floorKcal: 1900, otherDayKcal: 1100 }),
    null,
  );
});

Deno.test("checkReplacement : recette valide → aucun problème, kcal recalculées", () => {
  // 100 g de riz (352) + 200 g de poulet (220) = 572 kcal.
  const r = checkReplacement(replacementRecipe(100), 1, REPLACEMENT_CTX);
  assertEquals(r.problems, []);
  assertEquals(Math.round(r.kcal ?? 0), 572);
});

Deno.test("checkReplacement : hors ± 10 % ou jour sous la borne basse → refus", () => {
  const tooLow = checkReplacement(replacementRecipe(20), 1, REPLACEMENT_CTX);
  assertEquals(tooLow.problems.map((p) => p.kind), ["calories", "calories"]);
  const dayLow = checkReplacement(replacementRecipe(100), 1, {
    ...REPLACEMENT_CTX,
    otherDayKcal: 1200,
  });
  assertEquals(dayLow.problems.length, 1);
  assertEquals(dayLow.problems[0].message.includes("le jour totaliserait 1772 kcal"), true);
});

Deno.test("checkReplacement : titre déjà dans le plan, portions hors bornes, aliment interdit", () => {
  const dup = checkReplacement(replacementRecipe(100, " riz AU  poulet "), 1, REPLACEMENT_CTX);
  assertEquals(dup.problems.map((p) => p.kind), ["structure"]);
  const servings = checkReplacement(replacementRecipe(100), 5, REPLACEMENT_CTX);
  assertEquals(servings.problems.some((p) => p.message.includes("portions du repas")), true);
  const vegetarian = checkReplacement(replacementRecipe(100), 1, {
    ...REPLACEMENT_CTX,
    rules: { ...RULES, diet: "vegetarian" },
  });
  assertEquals(vegetarian.problems.some((p) => p.kind === "forbidden_food"), true);
  assertEquals(vegetarian.kcal, null);
});

Deno.test("normalizeTitle : casse, accents et espaces ignorés", () => {
  assertEquals(normalizeTitle("  Poêlée   de LÉGUMES "), "poelee de legumes");
});
