// Placement d'une recette favorite sur un repas prévu du plan (JAF-22).
//
// Logique pure, sans réseau : Supabase est injecté (voir `index.ts`). AUCUN appel à l'IA : la
// recette existe déjà, seules les portions sont calculées, en code.
// 1. POST uniquement (405), jeton `Authorization: Bearer …` obligatoire (401).
//    Corps : `{ "meal_id": entier, "recipe_id": entier }`, sinon 400.
// 2. Repas et plan lus avec le JETON DE L'APPELANT (RLS) : invisible → 404 `meal_not_found` ;
//    pas « prévu » → 409 `meal_not_replaceable`.
// 3. Recette lue avec le jeton de l'appelant ET présente dans ses `favorite_recipes`, sinon 404
//    `favorite_not_found` (la recette d'un autre utilisateur est invisible).
// 4. Profil revalidé (`context.ts`) ; la recette est recontrôlée contre les préférences ACTUELLES
//    (`checkRecipe` : allergènes, régime, aliments refusés, temps de cuisine) → 422
//    `favorite_not_allowed`, rien d'enregistré.
// 5. Calories du repas remplacé et des autres repas du jour recalculées en code depuis `foods` ;
//    fenêtre `replacementWindow` (± 10 % de l'ancien repas, total du jour dans `dailyBounds`, donc
//    jamais sous le plancher). Portions : `servingsForWindow` ; aucune portion possible → 422
//    `favorite_does_not_fit`.
// 6. Enregistrement en une transaction (`place_favorite_meal`, RLS de l'appelant) ; 200.
// Ni le jeton ni les préférences ne sont journalisés.

import { bearerToken, json, refuse } from "../_shared/http.ts";
import { servingsForWindow } from "../_shared/meal-plan/adjust.ts";
import {
  checkRecipe,
  recipeValues,
  ReplacementContext,
  replacementWindow,
} from "../_shared/meal-plan/check.ts";
import {
  filterCatalog,
  FoodRecord,
  isRefusal,
  nutritionContext,
  ProfileRecord,
} from "../_shared/meal-plan/context.ts";
import { dayKcalAround, PlanMealRecord } from "../_shared/meal-plan/meals.ts";
import { MEAL_TYPES, PlanRecipe, PlanStep } from "../_shared/meal-plan/schema.ts";

export type { FoodRecord, ProfileRecord } from "../_shared/meal-plan/context.ts";
export type { PlanMealRecord } from "../_shared/meal-plan/meals.ts";

/** Recette favorite complète (lue avec le jeton de l'appelant). */
export interface FavoriteRecipeRecord {
  id: number;
  title: string;
  servings: number | string;
  duration_minutes: number | string;
  steps: unknown;
  recipe_ingredients: { food_id: number; quantity: number | string; unit: string }[];
}

export interface PlaceFavoriteArgs {
  p_meal_id: number;
  p_recipe_id: number;
  p_servings: number;
}

/** Erreur d'enregistrement avec son code Postgres. */
export interface DatabaseError {
  code?: string;
}

export interface PlaceFavoriteDeps {
  /** Identifiant de l'utilisateur du jeton, ou `null` si le jeton est invalide. */
  getUserId(jwt: string): Promise<string | null>;
  /** Profil de l'appelant (lu avec son jeton : RLS), ou `null` s'il n'existe pas. */
  loadProfile(jwt: string, userId: string): Promise<ProfileRecord | null>;
  /** Tous les repas du plan qui contient `mealId` (RLS), ou `null` si ce repas est invisible. */
  loadPlanMeals(jwt: string, mealId: number): Promise<PlanMealRecord[] | null>;
  /** La recette `recipeId` si elle est dans les favoris de l'appelant (RLS), sinon `null`. */
  loadFavoriteRecipe(
    jwt: string,
    userId: string,
    recipeId: number,
  ): Promise<FavoriteRecipeRecord | null>;
  /** Table `foods` (lue avec le jeton de l'appelant). */
  loadFoods(jwt: string): Promise<FoodRecord[]>;
  /** Place la recette sur le repas en une transaction ; renvoie l'identifiant du nouveau repas. */
  placeFavorite(jwt: string, args: PlaceFavoriteArgs): Promise<number>;
}

const MEAL_NOT_FOUND = ["meal_not_found", "Ce repas est introuvable. Actualise ton plan."] as const;
const NOT_REPLACEABLE = [
  "meal_not_replaceable",
  "Ce repas ne peut plus être remplacé. Actualise ton plan.",
] as const;
const FAVORITE_NOT_FOUND = [
  "favorite_not_found",
  "Cette recette n'est plus dans tes favoris. Actualise ta liste.",
] as const;
const NOT_ALLOWED = [
  "favorite_not_allowed",
  "Cette recette ne respecte plus tes préférences (allergies, aliments refusés ou temps de cuisine).",
] as const;
const DOES_NOT_FIT = [
  "favorite_does_not_fit",
  "Cette recette ne rentre pas dans les calories de ce repas, même en ajustant les portions.",
] as const;

export async function handlePlaceFavorite(
  req: Request,
  deps: PlaceFavoriteDeps,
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
  const { meal_id: mealId, recipe_id: recipeId } = body as Record<string, unknown>;
  if (!isPositiveInt(mealId) || !isPositiveInt(recipeId)) {
    return refuse(400, "bad_request", "meal_id et recipe_id doivent être des entiers positifs.");
  }

  // --- Repas et plan (RLS de l'appelant) ---------------------------------------------------
  let planMeals: PlanMealRecord[] | null;
  try {
    planMeals = await deps.loadPlanMeals(jwt, mealId);
  } catch {
    console.error("place-favorite : lecture du plan impossible");
    return refuse(500, "internal", "Impossible de lire ton plan. Réessaie plus tard.");
  }
  const meal = planMeals?.find((m) => m.id === mealId);
  if (!planMeals || !meal) return refuse(404, ...MEAL_NOT_FOUND);
  if (meal.status !== "planned") return refuse(409, ...NOT_REPLACEABLE);
  if (!(MEAL_TYPES as readonly string[]).includes(meal.meal_type)) {
    return refuse(422, "meal_values_unknown", "Ce repas ne peut pas être remplacé.");
  }

  // --- Recette favorite (RLS de l'appelant) ------------------------------------------------
  let favorite: FavoriteRecipeRecord | null;
  try {
    favorite = await deps.loadFavoriteRecipe(jwt, userId, recipeId);
  } catch {
    console.error("place-favorite : lecture du favori impossible");
    return refuse(500, "internal", "Impossible de lire tes favoris. Réessaie plus tard.");
  }
  if (!favorite || favorite.id !== recipeId) return refuse(404, ...FAVORITE_NOT_FOUND);

  // --- Profil et préférences ACTUELLES ------------------------------------------------------
  let profile: ProfileRecord | null;
  try {
    profile = await deps.loadProfile(jwt, userId);
  } catch {
    console.error("place-favorite : lecture du profil impossible");
    return refuse(500, "internal", "Impossible de lire ton profil. Réessaie plus tard.");
  }
  const nutrition = nutritionContext(profile);
  if (isRefusal(nutrition)) return refuse(nutrition.status, nutrition.code, nutrition.error);
  const { prefs, rules } = nutrition;

  let foods: FoodRecord[];
  try {
    foods = await deps.loadFoods(jwt);
  } catch {
    console.error("place-favorite : lecture des aliments impossible");
    return refuse(500, "internal", "Impossible de lire la base d'aliments. Réessaie plus tard.");
  }
  const { allFoods, catalog } = filterCatalog(foods, rules);
  const allFoodsById = new Map(allFoods.map((f) => [f.id, f]));
  const catalogById = new Map(catalog.map((f) => [f.id, f]));

  // Allergènes, régime, aliments refusés et temps de cuisine revérifiés en code : les
  // préférences ont pu changer depuis la mise en favori.
  const recipe = toPlanRecipe(favorite);
  const problems = checkRecipe(
    recipe,
    {
      maxCookingMinutes: prefs.maxCookingMinutes,
      foods: catalogById,
      allFoods: allFoodsById,
      rules,
    },
    "Recette favorite",
  );
  if (problems.length > 0) return refuse(422, ...NOT_ALLOWED);

  // --- Portions calculées en code ------------------------------------------------------------
  const kcal = dayKcalAround(planMeals, meal, allFoodsById);
  if (!kcal) {
    return refuse(
      422,
      "meal_values_unknown",
      "Impossible de calculer les calories de ce jour : ce repas ne peut pas être remplacé.",
    );
  }
  const ctx: ReplacementContext = {
    maxCookingMinutes: prefs.maxCookingMinutes,
    foods: catalogById,
    allFoods: allFoodsById,
    rules,
    targetKcal: nutrition.targets.calories,
    floorKcal: nutrition.floorKcal,
    replacedKcal: kcal.replacedKcal,
    otherDayKcal: kcal.otherDayKcal,
    planTitles: [],
  };
  const kcalWindow = replacementWindow(ctx);
  const values = recipeValues(recipe, catalogById);
  const servings = kcalWindow && values
    ? servingsForWindow(values.kcal / recipe.servings, kcalWindow)
    : null;
  if (servings === null) return refuse(422, ...DOES_NOT_FIT);

  // --- Enregistrement ---------------------------------------------------------------------
  try {
    const newMealId = await deps.placeFavorite(jwt, {
      p_meal_id: mealId,
      p_recipe_id: recipeId,
      p_servings: servings,
    });
    return json(200, { meal_id: newMealId, servings });
  } catch (error) {
    const code = (error as DatabaseError | null)?.code;
    if (code === "P0002") return refuse(404, ...MEAL_NOT_FOUND);
    if (code === "55000") return refuse(409, ...NOT_REPLACEABLE);
    if (code === "23503") return refuse(404, ...FAVORITE_NOT_FOUND);
    console.error("place-favorite : échec de l'enregistrement");
    return refuse(500, "internal", "L'enregistrement du repas a échoué. Réessaie plus tard.");
  }
}

/** Recette lue en base → format contrôlé par `checkRecipe` (les numeric peuvent être du texte). */
export function toPlanRecipe(r: FavoriteRecipeRecord): PlanRecipe {
  const steps: PlanStep[] = Array.isArray(r.steps)
    ? r.steps.map((s) => {
      const step = (typeof s === "object" && s !== null ? s : {}) as Record<string, unknown>;
      const text = typeof step.text === "string" ? step.text : "";
      return typeof step.timer_seconds === "number"
        ? { text, timer_seconds: step.timer_seconds }
        : { text };
    })
    : [];
  return {
    key: String(r.id),
    title: r.title,
    servings: Number(r.servings),
    duration_minutes: Number(r.duration_minutes),
    ingredients: (r.recipe_ingredients ?? []).map((i) => ({
      food_id: i.food_id,
      quantity: Number(i.quantity),
      unit: i.unit as "g",
    })),
    steps,
  };
}

function isPositiveInt(value: unknown): value is number {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 1;
}
