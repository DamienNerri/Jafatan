// Remplacement d'un repas prévu (« Propose-moi autre chose », JAF-21).
//
// Logique pure, sans réseau : Supabase et l'IA sont injectés (voir `index.ts`).
// 1. POST uniquement (405), jeton `Authorization: Bearer …` obligatoire (401).
//    Corps : `{ "meal_id": entier }`, sinon 400.
// 2. Repas, plan et repas du plan lus avec le JETON DE L'APPELANT (RLS) : repas invisible → 404
//    `meal_not_found` ; repas pas « prévu » → 409 `meal_not_replaceable`.
// 3. Profil revalidé (`context.ts`, comme generate-meal-plan) : préférences absentes ou illisibles
//    → 422 `food_preferences_missing`, SANS appel à l'IA. Cibles et plancher calculés en code.
// 4. Calories du repas remplacé et des autres repas du jour recalculées en code depuis `foods` ;
//    impossible → 422 `meal_values_unknown`. Fenêtre du nouveau repas : ± 10 % de l'ancien et
//    total du jour dans `dailyBounds` (jamais sous le plancher) ; vide → 422 `replacement_invalid`.
// 5. Prompt versionné, sans nom, e-mail ni identifiant ; textes libres dans le bloc de données.
// 6. Contrôle en code (`checkReplacement`) ; si refus : UNE nouvelle demande listant les problèmes,
//    puis 422 `replacement_invalid`. IA indisponible : 503.
// 7. Enregistrement en une transaction (`replace_meal`, RLS de l'appelant) ; 200.
// Ni le jeton ni les préférences ne sont journalisés.

import {
  AIInvalidJSONError,
  AIPersonalDataError,
  AIUnavailableError,
  JSONSchema,
} from "../_shared/ai/types.ts";
import { validate } from "../_shared/ai/validate.ts";
import { bearerToken, json, refuse } from "../_shared/http.ts";
import {
  CatalogFood,
  checkReplacement,
  recipeValues,
  ReplacementContext,
  replacementWindow,
} from "../_shared/meal-plan/check.ts";
import {
  CATALOG_TOO_SMALL,
  filterCatalog,
  FoodRecord,
  isRefusal,
  MIN_CATALOG_SIZE,
  nutritionContext,
  ProfileRecord,
} from "../_shared/meal-plan/context.ts";
import {
  MEAL_TYPES,
  normalizeReplacement,
  PlanRecipe,
  REPLACE_MEAL_SCHEMA,
  ReplacementDraft,
} from "../_shared/meal-plan/schema.ts";
import {
  buildReplaceMealPrompt,
  buildReplaceRetryPrompt,
  REPLACE_MEAL_PROMPT_VERSION,
} from "../_shared/prompts/replace-meal.v1.ts";

export type { FoodRecord, ProfileRecord } from "../_shared/meal-plan/context.ts";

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

export interface ReplaceMealArgs {
  p_meal_id: number;
  p_recipe: {
    title: string;
    servings: number;
    duration_minutes: number;
    steps: { text: string; timer_seconds?: number }[];
    ingredients: { food_id: number; quantity: number; unit: "g" }[];
  };
  p_servings: number;
}

/** Erreur d'enregistrement avec son code Postgres (pour distinguer « introuvable » / « déjà remplacé »). */
export interface DatabaseError {
  code?: string;
}

export interface ReplaceMealDeps {
  /** Identifiant de l'utilisateur du jeton, ou `null` si le jeton est invalide. */
  getUserId(jwt: string): Promise<string | null>;
  /** Profil de l'appelant (lu avec son jeton : RLS), ou `null` s'il n'existe pas. */
  loadProfile(jwt: string, userId: string): Promise<ProfileRecord | null>;
  /** Tous les repas du plan qui contient `mealId` (RLS), ou `null` si ce repas est invisible. */
  loadPlanMeals(jwt: string, mealId: number): Promise<PlanMealRecord[] | null>;
  /** Table `foods` (lue avec le jeton de l'appelant). */
  loadFoods(jwt: string): Promise<FoodRecord[]>;
  /** Interface IA unique (`generateJSON`). */
  generate(prompt: string, schema: JSONSchema): Promise<unknown>;
  /** Remplace le repas en une transaction ; renvoie l'identifiant du nouveau repas. */
  replaceMeal(jwt: string, args: ReplaceMealArgs): Promise<number>;
}

const NOT_FOUND = ["meal_not_found", "Ce repas est introuvable. Actualise ton plan."] as const;
const NOT_REPLACEABLE = [
  "meal_not_replaceable",
  "Ce repas ne peut plus être remplacé. Actualise ton plan.",
] as const;

export async function handleReplaceMeal(req: Request, deps: ReplaceMealDeps): Promise<Response> {
  if (req.method !== "POST") {
    return json(405, { error: "Méthode non autorisée" }, { Allow: "POST" });
  }

  const jwt = bearerToken(req);
  if (!jwt) return refuse(401, "unauthenticated", "Non authentifié");
  let userId: string | null;
  try {
    userId = await deps.getUserId(jwt);
  } catch {
    userId = null;
  }
  if (!userId) return refuse(401, "unauthenticated", "Non authentifié");

  // --- Corps de la requête ----------------------------------------------------------------
  let body: unknown;
  try {
    body = await req.json();
  } catch {
    return refuse(400, "bad_request", "Corps JSON attendu.");
  }
  if (typeof body !== "object" || body === null || Array.isArray(body)) {
    return refuse(400, "bad_request", "Corps JSON attendu.");
  }
  const mealId = (body as Record<string, unknown>).meal_id;
  if (typeof mealId !== "number" || !Number.isSafeInteger(mealId) || mealId < 1) {
    return refuse(400, "bad_request", "meal_id doit être un entier positif.");
  }

  // --- Repas et plan (RLS de l'appelant) ---------------------------------------------------
  let planMeals: PlanMealRecord[] | null;
  try {
    planMeals = await deps.loadPlanMeals(jwt, mealId);
  } catch {
    console.error("replace-meal : lecture du plan impossible");
    return refuse(500, "internal", "Impossible de lire ton plan. Réessaie plus tard.");
  }
  const meal = planMeals?.find((m) => m.id === mealId);
  if (!planMeals || !meal) return refuse(404, ...NOT_FOUND);
  if (meal.status !== "planned") return refuse(409, ...NOT_REPLACEABLE);
  if (!includes(MEAL_TYPES, meal.meal_type)) {
    return refuse(422, "meal_values_unknown", "Ce repas ne peut pas être remplacé.");
  }

  // --- Profil et préférences (avant tout appel à l'IA) ------------------------------------
  let profile: ProfileRecord | null;
  try {
    profile = await deps.loadProfile(jwt, userId);
  } catch {
    console.error("replace-meal : lecture du profil impossible");
    return refuse(500, "internal", "Impossible de lire ton profil. Réessaie plus tard.");
  }
  const nutrition = nutritionContext(profile);
  if (isRefusal(nutrition)) return refuse(nutrition.status, nutrition.code, nutrition.error);
  const { prefs, rules } = nutrition;

  let foods: FoodRecord[];
  try {
    foods = await deps.loadFoods(jwt);
  } catch {
    console.error("replace-meal : lecture des aliments impossible");
    return refuse(500, "internal", "Impossible de lire la base d'aliments. Réessaie plus tard.");
  }
  const { allFoods, catalog } = filterCatalog(foods, rules);
  if (catalog.length < MIN_CATALOG_SIZE) {
    return refuse(CATALOG_TOO_SMALL.status, CATALOG_TOO_SMALL.code, CATALOG_TOO_SMALL.error);
  }
  const allFoodsById = new Map(allFoods.map((f) => [f.id, f]));

  // --- Calories recalculées en code (table foods complète) --------------------------------
  const replacedKcal = mealKcal(meal, allFoodsById);
  let otherDayKcal: number | null = 0;
  for (const m of planMeals) {
    if (m.id === mealId || m.date !== meal.date || m.status === "replaced") continue;
    const kcal = mealKcal(m, allFoodsById);
    otherDayKcal = kcal === null || otherDayKcal === null ? null : otherDayKcal + kcal;
  }
  if (replacedKcal === null || otherDayKcal === null) {
    return refuse(
      422,
      "meal_values_unknown",
      "Impossible de calculer les calories de ce jour : ce repas ne peut pas être remplacé.",
    );
  }

  const ctx: ReplacementContext = {
    maxCookingMinutes: prefs.maxCookingMinutes,
    foods: new Map(catalog.map((f) => [f.id, f])),
    allFoods: allFoodsById,
    rules,
    targetKcal: nutrition.targets.calories,
    floorKcal: nutrition.floorKcal,
    replacedKcal,
    otherDayKcal,
    planTitles: planMeals.map((m) => m.recipe?.title ?? "").filter((t) => t !== ""),
  };
  const kcalWindow = replacementWindow(ctx);
  if (!kcalWindow) return replacementInvalid();

  const prompt = buildReplaceMealPrompt({
    goal: nutrition.goal,
    mealType: meal.meal_type,
    minKcal: kcalWindow.min,
    maxKcal: kcalWindow.max,
    diet: prefs.diet,
    allergens: [...nutrition.allergens],
    maxCookingMinutes: prefs.maxCookingMinutes,
    budget: prefs.budget,
    catalog,
    avoidTitles: [...new Set(ctx.planTitles)],
    untrusted: { refusedFoods: prefs.refusedFoods, otherIntolerances: prefs.otherIntolerances },
  });

  // --- IA (2 demandes au plus) puis contrôle en code ---------------------------------------
  let accepted: Accepted | null = null;
  try {
    const first = await attempt(deps, prompt, ctx);
    accepted = first.accepted;
    if (!accepted) {
      const retry = buildReplaceRetryPrompt(prompt, first.problems);
      accepted = (await attempt(deps, retry, ctx)).accepted;
    }
  } catch (error) {
    if (error instanceof AIUnavailableError) {
      return refuse(
        503,
        "ai_unavailable",
        "Le service de menus est momentanément indisponible. Réessaie dans quelques minutes.",
      );
    }
    if (error instanceof AIPersonalDataError) {
      return refuse(
        422,
        "personal_data",
        "Tes préférences contiennent une donnée personnelle (adresse e-mail) : retire-la.",
      );
    }
    console.error("replace-meal : erreur inattendue pendant la génération");
    return refuse(500, "internal", "Le remplacement a échoué. Réessaie plus tard.");
  }
  if (!accepted) return replacementInvalid();

  // --- Enregistrement ---------------------------------------------------------------------
  try {
    const newMealId = await deps.replaceMeal(jwt, toRpcArgs(mealId, accepted));
    return json(200, { meal_id: newMealId, prompt_version: REPLACE_MEAL_PROMPT_VERSION });
  } catch (error) {
    const code = (error as DatabaseError | null)?.code;
    if (code === "P0002") return refuse(404, ...NOT_FOUND);
    if (code === "55000") return refuse(409, ...NOT_REPLACEABLE);
    console.error("replace-meal : échec de l'enregistrement du remplacement");
    return refuse(500, "internal", "L'enregistrement du repas a échoué. Réessaie plus tard.");
  }
}

interface Accepted {
  recipe: PlanRecipe;
  servings: number;
}

async function attempt(
  deps: ReplaceMealDeps,
  prompt: string,
  ctx: ReplacementContext,
): Promise<{ accepted: Accepted | null; problems: string[] }> {
  let raw: unknown;
  try {
    raw = await deps.generate(prompt, REPLACE_MEAL_SCHEMA);
  } catch (error) {
    if (error instanceof AIInvalidJSONError) {
      return { accepted: null, problems: ["Réponse non conforme au format JSON demandé."] };
    }
    throw error;
  }
  // Revalidation locale (ne fait pas confiance au fournisseur ni à un double de test).
  const schemaProblems = validate(raw, REPLACE_MEAL_SCHEMA);
  if (schemaProblems.length > 0) return { accepted: null, problems: schemaProblems.slice(0, 10) };
  const draft = normalizeReplacement(raw as ReplacementDraft);
  const check = checkReplacement(draft.recipe, draft.servings, ctx);
  if (check.problems.length > 0) {
    return { accepted: null, problems: check.problems.map((p) => p.message) };
  }
  return { accepted: draft, problems: [] };
}

function replacementInvalid(): Response {
  return refuse(
    422,
    "replacement_invalid",
    "Impossible de trouver une autre recette qui respecte toutes tes contraintes. Réessaie dans un moment.",
  );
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

/** Arguments de `replace_meal` : seule la recette contrôlée est envoyée (sans clé interne). */
export function toRpcArgs(mealId: number, accepted: Accepted): ReplaceMealArgs {
  const r = accepted.recipe;
  return {
    p_meal_id: mealId,
    p_recipe: {
      title: r.title,
      servings: r.servings,
      duration_minutes: r.duration_minutes,
      steps: r.steps,
      ingredients: r.ingredients.map((i) => ({
        food_id: i.food_id,
        quantity: i.quantity,
        unit: i.unit,
      })),
    },
    p_servings: accepted.servings,
  };
}

function includes<T extends string>(list: readonly T[], value: unknown): value is T {
  return typeof value === "string" && (list as readonly string[]).includes(value);
}
