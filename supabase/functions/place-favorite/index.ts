// Fonction serveur `place-favorite` : place une recette favorite sur un repas prévu (JAF-22).
//
// Aucune clé service role ici : toutes les lectures et l'écriture passent par le client Supabase
// créé avec le JETON DE L'APPELANT (RLS appliquée). SUPABASE_URL et SUPABASE_ANON_KEY sont
// fournies d'office par Supabase aux fonctions. Aucun appel à l'IA.
import { createClient } from "npm:@supabase/supabase-js@2";
import {
  FavoriteRecipeRecord,
  FoodRecord,
  handlePlaceFavorite,
  PlanMealRecord,
  ProfileRecord,
} from "./handler.ts";

const url = Deno.env.get("SUPABASE_URL") ?? "";
const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";

function clientFor(jwt: string) {
  return createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${jwt}` } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
}

const MEAL_COLUMNS =
  "id,date,meal_type,servings,status,recipe:recipes(title,servings,recipe_ingredients(food_id,quantity,unit))";
const RECIPE_COLUMNS =
  "id,title,servings,duration_minutes,steps,recipe_ingredients(food_id,quantity,unit)";

Deno.serve((req) =>
  handlePlaceFavorite(req, {
    async getUserId(jwt) {
      const { data, error } = await clientFor(jwt).auth.getUser(jwt);
      if (error || !data.user) return null;
      return data.user.id;
    },
    async loadProfile(jwt, userId) {
      const { data, error } = await clientFor(jwt)
        .from("profiles")
        .select(
          "weight_kg,height_cm,age_years,sex,activity,goal,pace,food_preferences,calorie_adjustment_kcal",
        )
        .eq("id", userId)
        .maybeSingle();
      if (error) throw error;
      return (data as ProfileRecord | null) ?? null;
    },
    async loadPlanMeals(jwt, mealId) {
      const client = clientFor(jwt);
      const { data: meal, error } = await client
        .from("meals")
        .select("plan_id")
        .eq("id", mealId)
        .maybeSingle();
      if (error) throw error;
      if (!meal) return null;
      const { data, error: mealsError } = await client
        .from("meals")
        .select(MEAL_COLUMNS)
        .eq("plan_id", (meal as { plan_id: number }).plan_id)
        .order("id");
      if (mealsError) throw mealsError;
      return (data ?? []) as unknown as PlanMealRecord[];
    },
    async loadFavoriteRecipe(jwt, userId, recipeId) {
      const { data, error } = await clientFor(jwt)
        .from("favorite_recipes")
        .select(`recipe:recipes(${RECIPE_COLUMNS})`)
        .eq("user_id", userId)
        .eq("recipe_id", recipeId)
        .maybeSingle();
      if (error) throw error;
      const row = data as { recipe: FavoriteRecipeRecord | null } | null;
      return row?.recipe ?? null;
    },
    async loadFoods(jwt) {
      const { data, error } = await clientFor(jwt)
        .from("foods")
        .select("id,name,aisle,kcal_per_100g,protein_g_per_100g,carbs_g_per_100g,fat_g_per_100g")
        .order("id")
        .limit(5000);
      if (error) throw error;
      return (data ?? []) as FoodRecord[];
    },
    async placeFavorite(jwt, args) {
      const { data, error } = await clientFor(jwt).rpc("place_favorite_meal", args);
      // L'erreur garde son `code` Postgres (P0002, 55000, 23503).
      if (error) throw error;
      return Number(data);
    },
  })
);
