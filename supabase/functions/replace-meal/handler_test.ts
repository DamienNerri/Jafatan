import { assertEquals, assertStringIncludes } from "../_shared/ai/assert.ts";
import { generateJSON } from "../_shared/ai/index.ts";
import { FakeProvider, fakeProvider, serverError, Step } from "../_shared/ai/testing.ts";
import { DATA_BLOCK_END, DATA_BLOCK_START } from "../_shared/prompts/meal-plan.v1.ts";
import { REPLACE_MEAL_PROMPT_VERSION } from "../_shared/prompts/replace-meal.v1.ts";
import {
  FoodRecord,
  handleReplaceMeal,
  PlanMealRecord,
  ProfileRecord,
  ReplaceMealArgs,
  ReplaceMealDeps,
} from "./handler.ts";

const CALLER = "11111111-1111-1111-1111-111111111111";
const EMAIL = "jean.dupont@exemple.fr";
// Faux JWT dont la charge utile contient l'e-mail (comme un vrai jeton Supabase).
const VALID_JWT = `entete.${btoa(JSON.stringify({ sub: CALLER, email: EMAIL }))}.signature`;
const DAY = "2026-12-21";
const LUNCH_ID = 102;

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
  food(15054, "Noix de cajou, grillée, non salée", "grocery", 618.0, 17.4, 21.3, 48.1),
  food(20587, "Lentille verte, bouillie/cuite à l'eau", "grocery", 127.0, 10.1, 16.2, 0.58),
  food(13086, "Pomme Golden, pulpe, crue", "fruitsVegetables", 54.9, 0, 11.7, 0),
  food(22000, "Oeuf, cru", "dairyEggs", 140.0, 12.7, 0.27, 9.83),
  food(7001, "Pain, baguette, courante", "bakery", 287.0, 8.27, 58.3, 1.4),
  food(20009, "Carotte, crue", "fruitsVegetables", 40.2, 0.63, 7.59, 0),
  food(26039, "Thon, au naturel, appertisé, égoutté", "grocery", 111.0, 26.8, 0, 0.4),
  food(9810, "Pâtes sèches standard, crues", "grocery", 336.0, 11.5, 65.8, 1.79),
  food(20020, "Courgette, pulpe et peau, crue", "fruitsVegetables", 16.5, 1.23, 1.8, 0.26),
  food(13034, "Orange, pulpe, crue", "fruitsVegetables", 46.0, 0.8, 9.0, 0.2),
  food(20030, "Haricot vert, cuit", "fruitsVegetables", 29.0, 2.0, 3.5, 0.2),
  { ...food(20039, "Poireau, cru", "fruitsVegetables", 0, 0, 0, 0), kcal_per_100g: "27.5" },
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
// cible 2345 kcal, plancher 1500 kcal, bornes du jour [2110,5 ; 2579,5].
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
// fenêtre du nouveau repas [776,7 ; 949,3] kcal.
const BREAKFAST: Ing[] = [[9310, 120], [13005, 120], [19644, 200]];
const LUNCH: Ing[] = [[36017, 180], [9100, 150], [20302, 200], [17270, 10]];
const DINNER: Ing[] = [[26036, 150], [4003, 500], [20047, 200], [17270, 10]];

function planMeals(o: { dinnerServings?: number; lunchStatus?: string } = {}): PlanMealRecord[] {
  return [
    meal(101, "breakfast", "Porridge banane", BREAKFAST),
    meal(LUNCH_ID, "lunch", "Poulet riz brocoli", LUNCH, { status: o.lunchStatus }),
    meal(103, "dinner", "Saumon pommes de terre", DINNER, { servings: o.dinnerServings }),
    // Un autre jour, et un ancien repas déjà remplacé : jamais comptés dans le total du lundi.
    meal(104, "lunch", "Lentilles carottes", [[20587, 400]], { date: "2026-12-22" }),
    meal(105, "dinner", "Gratin de pâtes", [[9810, 900]], { status: "replaced" }),
  ];
}

// Pâtes 150 g (504) + thon 200 g (222) + courgette 200 g (33) + huile 10 g (90) = 849 kcal.
const PASTA: Ing[] = [[9810, 150], [26039, 200], [20020, 200], [17270, 10]];

function replacement(
  o: { ingredients?: Ing[]; servings?: number; title?: string; duration?: number } = {},
): string {
  return JSON.stringify({
    recipe: {
      title: o.title ?? "Pâtes au thon et courgettes",
      servings: 1,
      duration_minutes: o.duration ?? 20,
      ingredients: (o.ingredients ?? PASTA).map(([food_id, quantity]) => ({
        food_id,
        quantity,
        unit: "g",
      })),
      steps: [{ text: "Fais cuire les pâtes.", timer_seconds: 600 }, { text: "Mélange tout." }],
    },
    servings: o.servings ?? 1,
  });
}

interface Setup {
  deps: ReplaceMealDeps;
  provider: FakeProvider;
  saved: ReplaceMealArgs[];
  profileReads: number;
}

function setup(
  steps: Step[],
  o: {
    profile?: ProfileRecord | null;
    meals?: PlanMealRecord[] | null;
    saveError?: unknown;
    foods?: FoodRecord[];
  } = {},
): Setup {
  const provider = fakeProvider("mistral", steps);
  const saved: ReplaceMealArgs[] = [];
  const s: Setup = {
    provider,
    saved,
    profileReads: 0,
    deps: {
      getUserId: (jwt) => Promise.resolve(jwt === VALID_JWT ? CALLER : null),
      loadProfile: (jwt, userId) => {
        s.profileReads++;
        assertEquals(jwt, VALID_JWT);
        assertEquals(userId, CALLER);
        return Promise.resolve(o.profile === undefined ? profileRow() : o.profile);
      },
      loadPlanMeals: (jwt, mealId) => {
        assertEquals(jwt, VALID_JWT);
        const meals = o.meals === undefined ? planMeals() : o.meals;
        return Promise.resolve(meals && meals.some((m) => m.id === mealId) ? meals : null);
      },
      loadFoods: () => Promise.resolve(o.foods ?? FOODS),
      // Le vrai `generateJSON` (interface IA unique), branché sur un faux fournisseur.
      generate: (prompt, schema) =>
        generateJSON(prompt, schema, {
          env: (name) => (name === "MISTRAL_API_KEY" ? "cle-test" : undefined),
          providers: { mistral: () => provider },
          sleep: () => Promise.resolve(),
          forbidden: [],
        }),
      replaceMeal: (jwt, args) => {
        assertEquals(jwt, VALID_JWT);
        if (o.saveError !== undefined) return Promise.reject(o.saveError);
        saved.push(args);
        return Promise.resolve(777);
      },
    },
  };
  return s;
}

function request(
  init: { method?: string; auth?: string | null; body?: unknown; rawBody?: string } = {},
): Request {
  const headers = new Headers({ "Content-Type": "application/json" });
  if (init.auth !== null) headers.set("Authorization", init.auth ?? `Bearer ${VALID_JWT}`);
  const method = init.method ?? "POST";
  return new Request("http://localhost/functions/v1/replace-meal", {
    method,
    headers,
    body: method === "GET"
      ? undefined
      : init.rawBody ?? JSON.stringify(init.body ?? { meal_id: LUNCH_ID }),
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

// --- Cas nominal ---------------------------------------------------------------------------

Deno.test("remplacement valide : replace_meal appelé avec la recette contrôlée", async () => {
  const s = setup([replacement()]);
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { meal_id: 777, prompt_version: REPLACE_MEAL_PROMPT_VERSION });
  assertEquals(s.provider.prompts.length, 1);
  assertEquals(s.saved, [{
    p_meal_id: LUNCH_ID,
    p_recipe: {
      title: "Pâtes au thon et courgettes",
      servings: 1,
      duration_minutes: 20,
      steps: [{ text: "Fais cuire les pâtes.", timer_seconds: 600 }, { text: "Mélange tout." }],
      ingredients: PASTA.map(([food_id, quantity]) => ({ food_id, quantity, unit: "g" })),
    },
    p_servings: 1,
  }]);
});

Deno.test("prompt : fenêtre calorique du code, type de repas et recettes à éviter", async () => {
  const s = setup([replacement()]);
  await handleReplaceMeal(request(), s.deps);
  const prompt = s.provider.prompts[0];
  assertStringIncludes(prompt, "lunch (déjeuner)");
  assertStringIncludes(prompt, "entre 777 et 949 kcal");
  assertStringIncludes(prompt, "Temps de cuisine maximum : 30 min.");
  // Titres du plan (y compris ceux des repas remplacés) dans le bloc de données, sans doublon.
  const start = prompt.indexOf(DATA_BLOCK_START);
  const end = prompt.indexOf(DATA_BLOCK_END);
  for (const title of ["Porridge banane", "Poulet riz brocoli", "Gratin de pâtes"]) {
    const at = prompt.indexOf(title);
    assertEquals(start < at && at < end, true);
  }
});

Deno.test("le prompt ne contient ni e-mail, ni identifiant de compte ou de repas, ni jeton", async () => {
  const s = setup([replacement()]);
  await handleReplaceMeal(request(), s.deps);
  const prompt = s.provider.prompts[0];
  assertEquals(prompt.includes("@"), false);
  assertEquals(prompt.includes(EMAIL), false);
  assertEquals(prompt.includes(CALLER), false);
  assertEquals(prompt.includes(VALID_JWT), false);
  assertEquals(prompt.includes(String(LUNCH_ID)), false);
  assertEquals(prompt.includes("meal_id"), false);
});

// --- Contrôles en code ---------------------------------------------------------------------

const MILK_ALLERGY = { ...PREFS, allergens: ["milk"] };
const WITH_COMTE: Ing[] = [[9810, 130], [26039, 150], [12110, 40], [17270, 5]];

Deno.test("allergène dans la réponse : nouvelle demande puis 422, rien d'enregistré", async () => {
  const s = setup([
    replacement({ ingredients: WITH_COMTE }),
    replacement({ ingredients: WITH_COMTE }),
  ], {
    profile: profileRow(MILK_ALLERGY),
  });
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "replacement_invalid");
  assertEquals(s.saved, []);
  assertEquals(s.provider.prompts.length, 2);
  // Le Comté n'est pas proposé à l'IA, et la nouvelle demande dit pourquoi il est refusé.
  assertEquals(s.provider.prompts[0].includes("\n12110|"), false);
  assertStringIncludes(s.provider.prompts[1], "Corrections demandées");
  assertStringIncludes(s.provider.prompts[1], "aliment 12110 (Comté) interdit");
});

Deno.test("allergène corrigé à la 2e demande : enregistré sans l'aliment allergène", async () => {
  const s = setup([replacement({ ingredients: WITH_COMTE }), replacement()], {
    profile: profileRow(MILK_ALLERGY),
  });
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 200);
  assertEquals(s.saved[0].p_recipe.ingredients.some((i) => i.food_id === 12110), false);
});

Deno.test("calories hors ± 10 % du repas remplacé : refusé", async () => {
  // 0,5 portion → 424,5 kcal (fenêtre 776,7 à 949,3).
  const s = setup([replacement({ servings: 0.5 }), replacement({ servings: 0.5 })]);
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "replacement_invalid");
  assertStringIncludes(s.provider.prompts[1], "± 10 % du repas remplacé");
  assertEquals(s.saved, []);
});

Deno.test("total du jour sous la borne basse (plancher) : refusé même à ± 10 % du repas", async () => {
  // Dîner à 0,76 portion → autres repas 1285,8 kcal ; 0,95 portion de pâtes = 806,6 kcal (dans
  // ± 10 % de 863) mais le jour ferait 2092 kcal < 2110,5.
  const meals = planMeals({ dinnerServings: 0.76 });
  const s = setup([replacement({ servings: 0.95 }), replacement({ servings: 0.95 })], { meals });
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "replacement_invalid");
  assertStringIncludes(s.provider.prompts[1], "le jour totaliserait 2092 kcal");
  // La fenêtre envoyée à l'IA tient déjà compte du total du jour.
  assertStringIncludes(s.provider.prompts[0], "entre 825 et 949 kcal");
});

Deno.test("fenêtre vide (jour déjà hors bornes) : 422 sans appel à l'IA", async () => {
  // Dîner à 0,2 portion : même +10 % sur le déjeuner, le jour reste sous la borne basse.
  const s = setup([replacement()], { meals: planMeals({ dinnerServings: 0.2 }) });
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "replacement_invalid");
  assertEquals(s.provider.prompts.length, 0);
});

Deno.test("recette déjà dans le plan (casse, accents, espaces) : refusée", async () => {
  const title = "  SAUMON   pommes de TERRE ";
  const s = setup([replacement({ title }), replacement({ title: "Gratin de pates" })]);
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 422);
  assertStringIncludes(s.provider.prompts[1], "déjà dans le plan de la semaine");
  assertEquals(s.saved, []);
});

Deno.test("temps de cuisine dépassé : refusé", async () => {
  const s = setup([replacement({ duration: 45 }), replacement({ duration: 45 })]);
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 422);
  assertStringIncludes(s.provider.prompts[1], "plus que le temps maximum (30 min)");
});

Deno.test("aliment inconnu : refusé", async () => {
  const unknown: Ing[] = [[9810, 150], [123456, 200]];
  const s = setup([replacement({ ingredients: unknown }), replacement({ ingredients: unknown })]);
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 422);
  assertStringIncludes(s.provider.prompts[1], "aliment 123456 inconnu.");
});

Deno.test("JSON non conforme puis recette valide : enregistrée", async () => {
  const s = setup(["pas du json", "{}", replacement()]);
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 200);
  assertStringIncludes(s.provider.prompts[2], "format JSON");
});

// --- Préférences, profil, repas ------------------------------------------------------------

const badPrefs: [string, unknown][] = [
  ["{}", {}],
  ["absentes", undefined],
  ["null", null],
  ["hors bornes", { ...PREFS, meals_per_day: 9 }],
  ["énumération inconnue", { ...PREFS, diet: "paleo" }],
  ["allergène inconnu", { ...PREFS, allergens: ["kiwi"] }],
];
for (const [label, prefs] of badPrefs) {
  Deno.test(`préférences ${label} : 422 food_preferences_missing sans appel à l'IA`, async () => {
    const s = setup([replacement()]);
    const row: Partial<ProfileRecord> = profileRow(prefs);
    if (prefs === undefined) delete row.food_preferences;
    const res = await handleReplaceMeal(
      request(),
      { ...s.deps, loadProfile: () => Promise.resolve(row as ProfileRecord) },
    );
    assertEquals(res.status, 422);
    assertEquals(await codeOf(res), "food_preferences_missing");
    assertEquals(s.provider.prompts.length, 0);
    assertEquals(s.saved, []);
  });
}

Deno.test("profil absent : 422 profile_missing sans appel à l'IA", async () => {
  const s = setup([replacement()], { profile: null });
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "profile_missing");
  assertEquals(s.provider.prompts.length, 0);
});

Deno.test("repas introuvable ou d'un autre utilisateur (invisible par RLS) : 404", async () => {
  const s = setup([replacement()]);
  const res = await handleReplaceMeal(request({ body: { meal_id: 999 } }), s.deps);
  assertEquals(res.status, 404);
  assertEquals(await codeOf(res), "meal_not_found");
  assertEquals(s.profileReads, 0);
  assertEquals(s.provider.prompts.length, 0);
});

Deno.test("repas déjà remplacé : 409 sans appel à l'IA", async () => {
  const s = setup([replacement()], { meals: planMeals({ lunchStatus: "replaced" }) });
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 409);
  assertEquals(await codeOf(res), "meal_not_replaceable");
  assertEquals(s.provider.prompts.length, 0);
});

Deno.test("repas déjà mangé : 409", async () => {
  const s = setup([replacement()], { meals: planMeals({ lunchStatus: "eaten" }) });
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 409);
});

Deno.test("calories d'un repas du jour incalculables : 422 meal_values_unknown sans IA", async () => {
  const meals = planMeals();
  meals[0] = { ...meals[0], recipe: { ...meals[0].recipe!, recipe_ingredients: [] } };
  const s = setup([replacement()], { meals });
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "meal_values_unknown");
  assertEquals(s.provider.prompts.length, 0);
});

// --- Authentification et requête -----------------------------------------------------------

Deno.test("sans Bearer : 401, ni repas ni profil lus, IA non appelée", async () => {
  const s = setup([replacement()]);
  const res = await handleReplaceMeal(request({ auth: null }), s.deps);
  assertEquals(res.status, 401);
  assertEquals(s.profileReads, 0);
  assertEquals(s.provider.prompts.length, 0);
});

Deno.test("jeton invalide : 401", async () => {
  const s = setup([replacement()]);
  const res = await handleReplaceMeal(request({ auth: "Bearer faux.jeton" }), s.deps);
  assertEquals(res.status, 401);
  assertEquals(s.provider.prompts.length, 0);
});

Deno.test("GET : 405", async () => {
  const s = setup([replacement()]);
  const res = await handleReplaceMeal(request({ method: "GET" }), s.deps);
  assertEquals(res.status, 405);
  assertEquals(res.headers.get("Allow"), "POST");
});

const badBodies: [string, Parameters<typeof request>[0]][] = [
  ["JSON illisible", { rawBody: "{" }],
  ["corps tableau", { body: [] }],
  ["meal_id absent", { body: {} }],
  ["meal_id texte", { body: { meal_id: "102" } }],
  ["meal_id décimal", { body: { meal_id: 1.5 } }],
  ["meal_id négatif", { body: { meal_id: -3 } }],
];
for (const [label, init] of badBodies) {
  Deno.test(`requête invalide (${label}) : 400 sans appel à l'IA`, async () => {
    const s = setup([replacement()]);
    const res = await handleReplaceMeal(request(init), s.deps);
    assertEquals(res.status, 400);
    assertEquals(s.provider.prompts.length, 0);
  });
}

// --- IA et enregistrement en erreur --------------------------------------------------------

Deno.test("IA indisponible : 503, rien d'enregistré", async () => {
  const s = setup([serverError(), serverError()]);
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 503);
  assertEquals(await codeOf(res), "ai_unavailable");
  assertEquals(s.saved, []);
});

Deno.test("e-mail saisi dans les intolérances : 422 personal_data avant tout appel à l'IA", async () => {
  const s = setup([replacement()], {
    profile: profileRow({ ...PREFS, other_intolerances: `écris-moi à ${EMAIL}` }),
  });
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "personal_data");
  assertEquals(s.provider.prompts.length, 0);
});

Deno.test("repas remplacé entre-temps (replace_meal : 55000) : 409", async () => {
  const s = setup([replacement()], { saveError: { code: "55000", message: "détail SQL" } });
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 409);
  assertEquals(await codeOf(res), "meal_not_replaceable");
});

Deno.test("repas invisible à l'enregistrement (replace_meal : P0002) : 404", async () => {
  const s = setup([replacement()], { saveError: { code: "P0002" } });
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 404);
});

Deno.test("échec de l'enregistrement : 500 sans détail interne", async () => {
  const s = setup([replacement()], { saveError: new Error("détail interne SQL") });
  const res = await silenced(() => handleReplaceMeal(request(), s.deps));
  assertEquals(res.status, 500);
  assertEquals((await res.text()).includes("SQL"), false);
});

Deno.test("catalogue trop pauvre après filtrage : 422 sans appel à l'IA", async () => {
  const s = setup([replacement()], { foods: FOODS.slice(0, 5) });
  const res = await handleReplaceMeal(request(), s.deps);
  assertEquals(res.status, 422);
  assertEquals(await codeOf(res), "catalog_too_small");
  assertEquals(s.provider.prompts.length, 0);
});
