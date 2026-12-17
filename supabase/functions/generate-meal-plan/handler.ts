// Génération du plan de repas de la semaine de l'appelant (IA + contrôle en code).
//
// Logique pure, sans réseau : Supabase et l'IA sont injectés (voir `index.ts`).
// 1. POST uniquement (405), jeton `Authorization: Bearer …` obligatoire (401).
//    Corps : `start_date` (yyyy-MM-dd) et `days` (1 à 14, 7 par défaut), sinon 400.
// 2. Profil de l'appelant lu avec SON jeton (RLS). Préférences alimentaires revalidées ici :
//    absentes ou illisibles → 422 `food_preferences_missing`, SANS appel à l'IA.
//    Cibles calculées en code (`targets.ts`), jamais reçues de l'app ni de l'IA.
// 3. Catalogue `foods` filtré en code (allergènes cochés et reconnus dans le texte libre, régime,
//    aliments refusés). Seul ce catalogue est proposé à l'IA.
// 4. Prompt versionné, sans nom, e-mail ni identifiant ; textes libres dans un bloc de données.
// 5. Contrôle en code de la réponse ; si refus : UNE nouvelle demande listant les problèmes ;
//    puis ajustement des portions (écart calorique seulement) ; sinon 422 `plan_invalid`.
//    IA indisponible : 503.
// 6. Enregistrement en une transaction (`create_meal_plan`, RLS de l'appelant) ; 200.
// Ni le jeton ni les préférences ne sont journalisés.

import {
  AIInvalidJSONError,
  AIPersonalDataError,
  AIUnavailableError,
  JSONSchema,
} from "../_shared/ai/types.ts";
import {
  detectAllergens,
  exclusionReasons,
  ExclusionRules,
  freeTextFoodWords,
} from "../_shared/foods/classify.ts";
import { Allergen, parseFoodPreferences } from "../_shared/nutrition/food-preferences.ts";
import {
  ACTIVITY_LEVELS,
  dailyCalorieFloor,
  GOALS,
  makeBodyProfile,
  PACES,
  SEXES,
  targets,
} from "../_shared/nutrition/targets.ts";
import { adjustPortions } from "../_shared/meal-plan/adjust.ts";
import {
  CatalogFood,
  checkPlan,
  CheckResult,
  expectedMealTypes,
  periodDates,
  PlanContext,
} from "../_shared/meal-plan/check.ts";
import { MEAL_PLAN_SCHEMA, MealPlanDraft, normalizeDraft } from "../_shared/meal-plan/schema.ts";
import { validate } from "../_shared/ai/validate.ts";
import {
  buildMealPlanPrompt,
  buildRetryPrompt,
  MEAL_PLAN_PROMPT_VERSION,
} from "../_shared/prompts/meal-plan.v1.ts";

/** Ligne `profiles` lue par la fonction (colonnes métier uniquement, sans nom ni e-mail). */
export interface ProfileRecord {
  weight_kg: number | string;
  height_cm: number | string;
  age_years: number | string;
  sex: string;
  activity: string;
  goal: string;
  pace: string;
  food_preferences: unknown;
}

/** Ligne `foods` (les colonnes numeric peuvent arriver en texte). */
export interface FoodRecord {
  id: number;
  name: string;
  aisle: string;
  kcal_per_100g: number | string;
  protein_g_per_100g: number | string;
  carbs_g_per_100g: number | string;
  fat_g_per_100g: number | string;
}

export interface CreateMealPlanArgs {
  p_start_date: string;
  p_days: number;
  p_recipes: unknown[];
  p_meals: unknown[];
}

export interface GenerateMealPlanDeps {
  /** Identifiant de l'utilisateur du jeton, ou `null` si le jeton est invalide. */
  getUserId(jwt: string): Promise<string | null>;
  /** Profil de l'appelant (lu avec son jeton : RLS), ou `null` s'il n'existe pas. */
  loadProfile(jwt: string, userId: string): Promise<ProfileRecord | null>;
  /** Table `foods` (lue avec le jeton de l'appelant). */
  loadFoods(jwt: string): Promise<FoodRecord[]>;
  /** Interface IA unique (`generateJSON`). */
  generate(prompt: string, schema: JSONSchema): Promise<unknown>;
  /** Enregistre le plan en une transaction ; renvoie l'identifiant du plan. */
  createMealPlan(jwt: string, args: CreateMealPlanArgs): Promise<number>;
}

export const DEFAULT_DAYS = 7;
export const MAX_DAYS = 14;
/** En dessous, le catalogue filtré est trop pauvre pour un plan varié. */
export const MIN_CATALOG_SIZE = 15;

const JSON_HEADERS = { "Content-Type": "application/json; charset=utf-8" };

function json(status: number, body: Record<string, unknown>, extra?: HeadersInit): Response {
  const headers = new Headers(JSON_HEADERS);
  if (extra) new Headers(extra).forEach((value, key) => headers.set(key, value));
  return new Response(JSON.stringify(body), { status, headers });
}

function refuse(status: number, code: string, error: string): Response {
  return json(status, { code, error });
}

/** Jeton du `Authorization: Bearer …`, ou `null` s'il est absent ou mal formé. */
export function bearerToken(req: Request): string | null {
  const header = req.headers.get("Authorization");
  if (!header) return null;
  const match = /^Bearer\s+(\S+)\s*$/i.exec(header);
  return match ? match[1] : null;
}

/** Date `yyyy-MM-dd` réelle (pas de 2026-02-30). */
export function isIsoDate(value: unknown): value is string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const t = Date.parse(`${value}T00:00:00Z`);
  return Number.isFinite(t) && new Date(t).toISOString().slice(0, 10) === value;
}

export async function handleGenerateMealPlan(
  req: Request,
  deps: GenerateMealPlanDeps,
): Promise<Response> {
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
  const { start_date: startDate, days: rawDays } = body as Record<string, unknown>;
  if (!isIsoDate(startDate)) {
    return refuse(400, "bad_request", "start_date doit être une date au format yyyy-MM-dd.");
  }
  const days = rawDays ?? DEFAULT_DAYS;
  if (typeof days !== "number" || !Number.isInteger(days) || days < 1 || days > MAX_DAYS) {
    return refuse(400, "bad_request", `days doit être un entier de 1 à ${MAX_DAYS}.`);
  }

  // --- Profil et préférences (avant tout appel à l'IA) ------------------------------------
  let profile: ProfileRecord | null;
  try {
    profile = await deps.loadProfile(jwt, userId);
  } catch {
    console.error("generate-meal-plan : lecture du profil impossible");
    return refuse(500, "internal", "Impossible de lire ton profil. Réessaie plus tard.");
  }
  if (!profile) {
    return refuse(422, "profile_missing", "Complète ton profil pour générer tes menus.");
  }
  const { sex, activity, goal, pace } = profile;
  if (
    !includes(SEXES, sex) || !includes(ACTIVITY_LEVELS, activity) || !includes(GOALS, goal) ||
    !includes(PACES, pace)
  ) {
    return refuse(422, "profile_invalid", "Ton profil est incomplet : mets-le à jour.");
  }
  let bodyProfile;
  try {
    bodyProfile = makeBodyProfile({
      weightKg: Number(profile.weight_kg),
      heightCm: Number(profile.height_cm),
      ageYears: Number(profile.age_years),
      sex,
      activity,
    });
  } catch {
    return refuse(422, "profile_invalid", "Ton profil est incomplet : mets-le à jour.");
  }
  const prefs = parseFoodPreferences(profile.food_preferences);
  if (!prefs) {
    return refuse(
      422,
      "food_preferences_missing",
      "Renseigne tes préférences alimentaires pour générer tes menus.",
    );
  }
  const goalTargets = targets(bodyProfile, goal, pace);
  const floorKcal = dailyCalorieFloor(bodyProfile, goal);

  // --- Catalogue filtré en code -----------------------------------------------------------
  // Le texte libre ne peut qu'AJOUTER des exclusions (allergènes reconnus, aliments nommés).
  const allergens = new Set<Allergen>([
    ...prefs.allergens,
    ...detectAllergens(prefs.otherIntolerances),
  ]);
  const rules: ExclusionRules = {
    diet: prefs.diet,
    allergens,
    refused: [...prefs.refusedFoods, ...freeTextFoodWords(prefs.otherIntolerances)],
  };
  let foods: FoodRecord[];
  try {
    foods = await deps.loadFoods(jwt);
  } catch {
    console.error("generate-meal-plan : lecture des aliments impossible");
    return refuse(500, "internal", "Impossible de lire la base d'aliments. Réessaie plus tard.");
  }
  const allFoods = foods.map(toCatalogFood).filter((f): f is CatalogFood => f !== null);
  const catalog = allFoods.filter((f) => exclusionReasons(f, rules).length === 0);
  if (catalog.length < MIN_CATALOG_SIZE) {
    return refuse(
      422,
      "catalog_too_small",
      "Avec tes allergies et aliments refusés, il reste trop peu d'aliments pour un menu varié.",
    );
  }

  const ctx: PlanContext = {
    startDate,
    days,
    mealsPerDay: prefs.mealsPerDay,
    maxCookingMinutes: prefs.maxCookingMinutes,
    targetKcal: goalTargets.calories,
    floorKcal,
    foods: new Map(catalog.map((f) => [f.id, f])),
    allFoods: new Map(allFoods.map((f) => [f.id, f])),
    rules,
  };

  const prompt = buildMealPlanPrompt({
    goal,
    targets: goalTargets,
    floorKcal,
    diet: prefs.diet,
    allergens: [...allergens],
    maxCookingMinutes: prefs.maxCookingMinutes,
    budget: prefs.budget,
    batchCooking: prefs.batchCooking,
    mealTypes: expectedMealTypes(prefs.mealsPerDay),
    dates: periodDates(startDate, days),
    catalog,
    untrusted: { refusedFoods: prefs.refusedFoods, otherIntolerances: prefs.otherIntolerances },
  });

  // --- IA (2 demandes au plus) puis contrôle en code ---------------------------------------
  const attempts: Attempt[] = [];
  try {
    attempts.push(await attempt(deps, prompt, ctx));
    if (!isValid(attempts[0])) {
      const retry = buildRetryPrompt(prompt, attempts[0].problems);
      attempts.push(await attempt(deps, retry, ctx));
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
    console.error("generate-meal-plan : erreur inattendue pendant la génération");
    return refuse(500, "internal", "La génération a échoué. Réessaie plus tard.");
  }

  let accepted = attempts.find(isValid)?.draft ?? null;
  if (!accepted) {
    // Ajustement des portions : seulement si TOUS les problèmes sont caloriques.
    for (const a of [...attempts].reverse()) {
      if (!a.draft || a.problems.length === 0) continue;
      if (!a.check || !a.check.problems.every((p) => p.kind === "calories")) continue;
      const adjusted = adjustPortions(a.draft, ctx.targetKcal, ctx.foods);
      if (adjusted && checkPlan(adjusted, ctx).problems.length === 0) {
        accepted = adjusted;
        break;
      }
    }
  }
  if (!accepted) {
    return refuse(
      422,
      "plan_invalid",
      "Impossible de composer un menu qui respecte toutes tes contraintes. Réessaie dans un moment.",
    );
  }

  // --- Enregistrement ---------------------------------------------------------------------
  try {
    const planId = await deps.createMealPlan(jwt, toRpcArgs(accepted, startDate, days));
    return json(200, { plan_id: planId, prompt_version: MEAL_PLAN_PROMPT_VERSION });
  } catch {
    console.error("generate-meal-plan : échec de l'enregistrement du plan");
    return refuse(500, "internal", "L'enregistrement du menu a échoué. Réessaie plus tard.");
  }
}

interface Attempt {
  draft: MealPlanDraft | null;
  check: CheckResult | null;
  problems: string[];
}

function isValid(a: Attempt): boolean {
  return a.draft !== null && a.problems.length === 0;
}

async function attempt(
  deps: GenerateMealPlanDeps,
  prompt: string,
  ctx: PlanContext,
): Promise<Attempt> {
  let raw: unknown;
  try {
    raw = await deps.generate(prompt, MEAL_PLAN_SCHEMA);
  } catch (error) {
    if (error instanceof AIInvalidJSONError) {
      return {
        draft: null,
        check: null,
        problems: ["Réponse non conforme au format JSON demandé."],
      };
    }
    throw error;
  }
  // Revalidation locale (ne fait pas confiance au fournisseur ni à un double de test).
  const schemaProblems = validate(raw, MEAL_PLAN_SCHEMA);
  if (schemaProblems.length > 0) {
    return { draft: null, check: null, problems: schemaProblems.slice(0, 10) };
  }
  const draft = normalizeDraft(raw as MealPlanDraft);
  const check = checkPlan(draft, ctx);
  return { draft, check, problems: check.problems.map((p) => p.message) };
}

function toCatalogFood(f: FoodRecord): CatalogFood | null {
  const food: CatalogFood = {
    id: f.id,
    name: f.name,
    aisle: f.aisle,
    kcalPer100g: Number(f.kcal_per_100g),
    proteinGPer100g: Number(f.protein_g_per_100g),
    carbsGPer100g: Number(f.carbs_g_per_100g),
    fatGPer100g: Number(f.fat_g_per_100g),
  };
  const values = [food.kcalPer100g, food.proteinGPer100g, food.carbsGPer100g, food.fatGPer100g];
  if (!Number.isInteger(food.id) || typeof food.name !== "string") return null;
  return values.every((v) => Number.isFinite(v) && v >= 0) ? food : null;
}

/** Lignes envoyées à `create_meal_plan` : seules les recettes utilisées sont enregistrées. */
export function toRpcArgs(
  draft: MealPlanDraft,
  startDate: string,
  days: number,
): CreateMealPlanArgs {
  const used = new Set(draft.days.flatMap((d) => d.meals.map((m) => m.recipe_key)));
  return {
    p_start_date: startDate,
    p_days: days,
    p_recipes: draft.recipes.filter((r) => used.has(r.key)).map((r) => ({
      key: r.key,
      title: r.title,
      servings: r.servings,
      duration_minutes: r.duration_minutes,
      steps: r.steps,
      ingredients: r.ingredients.map((i) => ({
        food_id: i.food_id,
        quantity: i.quantity,
        unit: i.unit,
      })),
    })),
    p_meals: draft.days.flatMap((d) =>
      d.meals.map((m) => ({
        date: d.date,
        meal_type: m.meal_type,
        recipe_key: m.recipe_key,
        servings: m.servings,
      }))
    ),
  };
}

function includes<T extends string>(list: readonly T[], value: unknown): value is T {
  return typeof value === "string" && (list as readonly string[]).includes(value);
}
