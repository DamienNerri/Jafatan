import { assertEquals } from "../_shared/ai/assert.ts";
import { servingsForWindow } from "../_shared/meal-plan/adjust.ts";
import {
  FavoriteRecipeRecord,
  FoodRecord,
  handlePlaceFavorite,
  PlaceFavoriteArgs,
  PlaceFavoriteDeps,
  PlanMealRecord,
  ProfileRecord,
} from "./handler.ts";

const CALLER = "11111111-1111-1111-1111-111111111111";
const VALID_JWT = `entete.${btoa(JSON.stringify({ sub: CALLER }))}.signature`;
const DAY = "2026-12-21";
const LUNCH_ID = 102;
const FAVORITE_ID = 501;

// Valeurs Ciqual 2020 (pour 100 g) recopiées de la migration foods_ciqual_data.
const FOODS: FoodRecord[] = [
  food(9310, "Avoine, crue", "grocery", 378.0, 16.9, 55.7, 6.9),
  food(13005, "Banane, pulpe, crue", "fruitsVegetables", 90.5, 1.06, 19.7, 0),
  food(19644, "Fromage blanc nature, 0% MG", "dairyEggs", 49.4, 7.95, 3.89, 0.04),
  food(36017, "Poulet, filet, sans peau, cru", "meatFish", 110.0, 23.4, 0, 1.5),
  food(9100, "Riz blanc, cru", "grocery", 352.0, 7.04, 78.0, 0.91),
  food(20302, "Brocoli, bouilli/cuit à l'eau, croquant", "fruitsVegetables", 23.5, 2.5, 1.23, 0.4),
  food(17270, "Huile d'olive vierge extra", "grocery", 900.0, 0, 0, 99.9),
  food(26036, "Saumon, cru, élevage", "meatFish", 194.0, 20.5, 0, 12.4),
  food(4003, "Pomme de terre, bouillie/cuite à l'eau", "fruitsVegetables", 80.5, 1.8, 16.7, 0.34),
  food(20047, "Tomate, crue", "fruitsVegetables", 19.3, 0.86, 2.49, 0.26),
  food(12110, "Comté", "dairyEggs", 418.0, 27.2, 0, 34.6),
  food(26039, "Thon, au naturel, appertisé, égoutté", "grocery", 111.0, 26.8, 0, 0.4),
  food(9810, "Pâtes sèches standard, crues", "grocery", 336.0, 11.5, 65.8, 1.79),
  food(20020, "Courgette, pulpe et peau, crue", "fruitsVegetables", 16.5, 1.23, 1.8, 0.26),
];

function food(
  id: number,
  name: string,
  aisle: string,
  kcal: number,
  p: number,
  c: number,
  f: number,
): FoodRecord {
  return {
    id,
    name,
    aisle,
    kcal_per_100g: kcal,
    protein_g_per_100g: p,
    carbs_g_per_100g: c,
    fat_g_per_100g: f,
  };
}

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

// Homme, 80 kg, 180 cm, 30 ans, activité modérée, perte modérée :
// cible 2345 kcal, plancher 1780 kcal, bornes du jour [2110,5 ; 2579,5].
function profileRow(prefs: unknown = PREFS): ProfileRecord {
  return {
    weight_kg: "80.00",
    height_cm: "180.0",
    age_years: 30,
    sex: "male",
    activity: "moderate",
    goal: "loseWeight",
    pace: "moderate",
    food_preferences: prefs,
  };
}

type Ing = [number, number];

function meal(
  id: number,
  meal_type: string,
  title: string,
  ingredients: Ing[],
  o: { servings?: number | string; status?: string; date?: string } = {},
): PlanMealRecord {
  return {
    id,
    date: o.date ?? DAY,
    meal_type,
    servings: o.servings ?? "1.00",
    status: o.status ?? "planned",
    recipe: {
      title,
      servings: 1,
      recipe_ingredients: ingredients.map(([food_id, quantity]) => ({
        food_id,
        quantity: String(quantity),
        unit: "g",
      })),
    },
  };
}

// 661 + 863 + 822,1 = 2346,1 kcal le lundi ; le déjeuner (863 kcal) est remplacé :
// fenêtre du nouveau repas [776,7 ; 949,3] kcal (autres repas : 1483,1 kcal).
const BREAKFAST: Ing[] = [[9310, 120], [13005, 120], [19644, 200]];
const LUNCH: Ing[] = [[36017, 180], [9100, 150], [20302, 200], [17270, 10]];
const DINNER: Ing[] = [[26036, 150], [4003, 500], [20047, 200], [17270, 10]];

function planMeals(o: { lunchStatus?: string } = {}): PlanMealRecord[] {
  return [
    meal(101, "breakfast", "Porridge banane", BREAKFAST),
    meal(LUNCH_ID, "lunch", "Poulet riz brocoli", LUNCH, { status: o.lunchStatus }),
    meal(103, "dinner", "Saumon pommes de terre", DINNER),
    // Un autre jour, et un ancien repas déjà remplacé : jamais comptés dans le total du lundi.
    meal(104, "lunch", "Pâtes au thon", [[9810, 400]], { date: "2026-12-22" }),
    meal(105, "dinner", "Gratin de pâtes", [[9810, 900]], { status: "replaced" }),
  ];
}

// Recette favorite pour 2 portions : pâtes 200 g (672) + thon 200 g (222) + courgette 200 g (33)
// + huile 10 g (90) = 1017 kcal, soit 508,5 kcal la portion.
const PASTA: Ing[] = [[9810, 200], [26039, 200], [20020, 200], [17270, 10]];

function favorite(
  o: { ingredients?: Ing[]; duration?: number; id?: number; servings?: number | string } = {},
): FavoriteRecipeRecord {
  return {
    id: o.id ?? FAVORITE_ID,
    title: "Pâtes au thon et courgettes",
    servings: o.servings ?? 2,
    duration_minutes: o.duration ?? 20,
    steps: [{ text: "Fais cuire les pâtes.", timer_seconds: 600 }, { text: "Mélange tout." }],
    recipe_ingredients: (o.ingredients ?? PASTA).map(([food_id, quantity]) => ({
      food_id,
      quantity: String(quantity),
      unit: "g",
    })),
  };
}

interface Setup {
  deps: PlaceFavoriteDeps;
  saved: PlaceFavoriteArgs[];
  aiCalls: number;
}

function setup(
  o: {
    profile?: ProfileRecord | null;
    meals?: PlanMealRecord[] | null;
    favorite?: FavoriteRecipeRecord | null;
    saveError?: unknown;
  } = {},
): Setup {
  const saved: PlaceFavoriteArgs[] = [];
  const s: Setup = {
    saved,
    aiCalls: 0,
    deps: {
      getUserId: (jwt) => Promise.resolve(jwt === VALID_JWT ? CALLER : null),
      loadProfile: (jwt, userId) => {
        assertEquals(jwt, VALID_JWT);
        assertEquals(userId, CALLER);
        return Promise.resolve(o.profile === undefined ? profileRow() : o.profile);
      },
      loadPlanMeals: (jwt, mealId) => {
        assertEquals(jwt, VALID_JWT);
        const meals = o.meals === undefined ? planMeals() : o.meals;
        return Promise.resolve(meals && meals.some((m) => m.id === mealId) ? meals : null);
      },
      // Comme la RLS + le filtre `favorite_recipes` : seule la recette favorite de l'appelant
      // est visible.
      loadFavoriteRecipe: (jwt, userId, recipeId) => {
        assertEquals(jwt, VALID_JWT);
        assertEquals(userId, CALLER);
        const fav = o.favorite === undefined ? favorite() : o.favorite;
        return Promise.resolve(fav && fav.id === recipeId ? fav : null);
      },
      loadFoods: () => Promise.resolve(FOODS),
      placeFavorite: (jwt, args) => {
        assertEquals(jwt, VALID_JWT);
        if (o.saveError !== undefined) return Promise.reject(o.saveError);
        saved.push(args);
        return Promise.resolve(888);
      },
    },
  };
  // Espion : si le handler appelait l'IA par un `generate` injecté, ce compteur bougerait.
  Object.assign(s.deps, {
    generate: () => {
      s.aiCalls++;
      return Promise.reject(new Error("aucun appel à l'IA attendu"));
    },
  });
  return s;
}

function request(
  init: { method?: string; auth?: string | null; body?: unknown; rawBody?: string } = {},
): Request {
  const headers = new Headers({ "Content-Type": "application/json" });
  if (init.auth !== null) headers.set("Authorization", init.auth ?? `Bearer ${VALID_JWT}`);
  const method = init.method ?? "POST";
  return new Request("http://localhost/functions/v1/place-favorite", {
    method,
    headers,
    body: method === "GET"
      ? undefined
      : init.rawBody ?? JSON.stringify(init.body ?? { meal_id: LUNCH_ID, recipe_id: FAVORITE_ID }),
  });
}

async function codeOf(res: Response): Promise<string> {
  return (await res.json()).code;
}

function silenced<T>(fn: () => Promise<T>): Promise<T> {
  const original = console.error;
  console.error = () => {};
  return fn().finally(() => {
    console.error = original;
  });
}

// --- Règle de portions ---------------------------------------------------------------------

Deno.test("servingsForWindow : milieu de la fenêtre arrondi au quart", () => {
  // 508,5 kcal la portion, fenêtre [776,7 ; 949,3] : milieu 863 → 1,697 → 1,75 (889,9 kcal).
  assertEquals(servingsForWindow(508.5, { min: 776.7, max: 949.3 }), 1.75);
  assertEquals(servingsForWindow(400, { min: 360, max: 440 }), 1);
});

Deno.test("servingsForWindow : le quart le plus proche reste DANS la fenêtre", () => {
  // Fenêtre [1050 ; 1150], 1000 kcal la portion : 1 portion (1000) trop peu, 1,25 (1250) trop.
  assertEquals(servingsForWindow(1000, { min: 1050, max: 1150 }), null);
  // Fenêtre [900 ; 1300], 1000 kcal la portion : milieu 1,1 → 1 (dans la fenêtre).
  assertEquals(servingsForWindow(1000, { min: 900, max: 1300 }), 1);
  // Fenêtre [1100 ; 1300] : milieu 1,2 → 1,25 (1250 kcal, dans la fenêtre).
  assertEquals(servingsForWindow(1000, { min: 1100, max: 1300 }), 1.25);
});

Deno.test("servingsForWindow : bornes 0,25 et 4 portions", () => {
  // Recette très légère : il faudrait 10 portions, 4 au plus → 400 kcal < 900 : refus.
  assertEquals(servingsForWindow(100, { min: 900, max: 1100 }), null);
  // Recette très calorique : moins d'un quart de portion → refus.
  assertEquals(servingsForWindow(5000, { min: 500, max: 600 }), null);
  // Exactement 4 et 0,25 portions restent possibles.
  assertEquals(servingsForWindow(250, { min: 950, max: 1100 }), 4);
  assertEquals(servingsForWindow(2000, { min: 450, max: 550 }), 0.25);
});

Deno.test("servingsForWindow : entrées invalides → null", () => {
  assertEquals(servingsForWindow(0, { min: 100, max: 200 }), null);
  assertEquals(servingsForWindow(Number.NaN, { min: 100, max: 200 }), null);
  assertEquals(servingsForWindow(100, { min: 300, max: 200 }), null);
});

// --- Cas nominal ---------------------------------------------------------------------------

Deno.test("placement valide : portions calculées en code, recette existante réutilisée", async () => {
  const s = setup();
  const res = await handlePlaceFavorite(request(), s.deps);
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { meal_id: 888, servings: 1.75 });
  assertEquals(s.saved, [{ p_meal_id: LUNCH_ID, p_recipe_id: FAVORITE_ID, p_servings: 1.75 }]);
  assertEquals(s.aiCalls, 0);
});

Deno.test("le total du jour reste dans les bornes, jamais sous le plancher", async () => {
  const s = setup();
  await handlePlaceFavorite(request(), s.deps);
  const dayKcal = 661 + 822.1 + 508.5 * s.saved[0].p_servings;
  assertEquals(dayKcal >= 2110.5 && dayKcal <= 2579.5, true);
  assertEquals(dayKcal >= 1780, true);
});

// --- Refus ---------------------------------------------------------------------------------

Deno.test("favori d'un autre utilisateur ou recette non favorite : 404, rien d'enregistré", async () => {
  const s = setup({ favorite: null });
  const res = await handlePlaceFavorite(request(), s.deps);
  assertEquals(res.status, 404);
  assertEquals(await codeOf(res), "favorite_not_found");
  assertEquals(s.saved, []);

  const other = setup();
  const res2 = await handlePlaceFavorite(
    request({ body: { meal_id: LUNCH_ID, recipe_id: 999 } }),
    other.deps,
  );
  assertEquals(res2.status, 404);
  assertEquals(await codeOf(res2), "favorite_not_found");
  assertEquals(other.saved, []);
});

Deno.test("allergène ajouté depuis la mise en favori : 422 sans enregistrement", async () => {
  const withComte: Ing[] = [[9810, 150], [26039, 150], [12110, 40], [17270, 5]];
  const s = setup({
    favorite: favorite({ ingredients: withComte }),
    profile: profileRow({ ...PREFS, allergens: ["milk"] }),
  });
  const res = await handlePlaceFavorite(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "favorite_not_allowed");
  assertEquals(s.saved, []);
  assertEquals(s.aiCalls, 0);
});

Deno.test("aliment refusé depuis la mise en favori : 422", async () => {
  const s = setup({ profile: profileRow({ ...PREFS, refused_foods: ["thon"] }) });
  const res = await handlePlaceFavorite(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "favorite_not_allowed");
  assertEquals(s.saved, []);
});

Deno.test("régime devenu végétarien : recette au thon refusée", async () => {
  const s = setup({ profile: profileRow({ ...PREFS, diet: "vegetarian" }) });
  const res = await handlePlaceFavorite(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "favorite_not_allowed");
});

Deno.test("temps de cuisine devenu trop court : 422", async () => {
  const s = setup({ profile: profileRow({ ...PREFS, max_cooking_minutes: 15 }) });
  const res = await handlePlaceFavorite(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "favorite_not_allowed");
});

Deno.test("recette hors fenêtre même en ajustant les portions : 422", async () => {
  // Courgette seule, 100 g pour 1 portion : 16,5 kcal ; 4 portions = 66 kcal ≪ 776,7.
  const s = setup({ favorite: favorite({ ingredients: [[20020, 100]], servings: 1 }) });
  const res = await handlePlaceFavorite(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "favorite_does_not_fit");
  assertEquals(s.saved, []);
});

Deno.test("repas déjà remplacé : 409 ; repas invisible : 404", async () => {
  const s = setup({ meals: planMeals({ lunchStatus: "replaced" }) });
  const res = await handlePlaceFavorite(request(), s.deps);
  assertEquals(res.status, 409);
  assertEquals(await codeOf(res), "meal_not_replaceable");

  const s2 = setup({ meals: null });
  const res2 = await handlePlaceFavorite(request(), s2.deps);
  assertEquals(res2.status, 404);
  assertEquals(await codeOf(res2), "meal_not_found");
});

Deno.test("préférences absentes : 422 food_preferences_missing", async () => {
  const s = setup({ profile: profileRow(null) });
  const res = await handlePlaceFavorite(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "food_preferences_missing");
  assertEquals(s.saved, []);
});

Deno.test("non authentifié : 401", async () => {
  const s = setup();
  assertEquals((await handlePlaceFavorite(request({ auth: null }), s.deps)).status, 401);
  assertEquals(
    (await handlePlaceFavorite(request({ auth: "Bearer faux" }), s.deps)).status,
    401,
  );
  assertEquals(s.saved, []);
});

Deno.test("méthode et corps invalides : 405 et 400", async () => {
  const s = setup();
  assertEquals((await handlePlaceFavorite(request({ method: "GET" }), s.deps)).status, 405);
  assertEquals((await handlePlaceFavorite(request({ rawBody: "{" }), s.deps)).status, 400);
  assertEquals(
    (await handlePlaceFavorite(request({ body: { meal_id: LUNCH_ID } }), s.deps)).status,
    400,
  );
  assertEquals(
    (await handlePlaceFavorite(request({ body: { meal_id: 1.5, recipe_id: 2 } }), s.deps)).status,
    400,
  );
});

Deno.test("erreurs d'enregistrement : codes Postgres traduits", async () => {
  const cases: [string, number, string][] = [
    ["P0002", 404, "meal_not_found"],
    ["55000", 409, "meal_not_replaceable"],
    ["23503", 404, "favorite_not_found"],
  ];
  for (const [pg, status, code] of cases) {
    const s = setup({ saveError: { code: pg } });
    const res = await handlePlaceFavorite(request(), s.deps);
    assertEquals(res.status, status);
    assertEquals(await codeOf(res), code);
  }
  const s = setup({ saveError: new Error("boom") });
  const res = await silenced(() => handlePlaceFavorite(request(), s.deps));
  assertEquals(res.status, 500);
  assertEquals(await codeOf(res), "internal");
});
