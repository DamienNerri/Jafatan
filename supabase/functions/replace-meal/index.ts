// Fonction serveur `replace-meal` : remplace un repas prévu de l'appelant (JAF-21).
//
// Aucune clé service role ici : toutes les lectures et l'écriture passent par le client Supabase
// créé avec le JETON DE L'APPELANT (RLS appliquée). SUPABASE_URL et SUPABASE_ANON_KEY sont
// fournies d'office par Supabase aux fonctions ; MISTRAL_API_KEY (et GEMINI_API_KEY, facultative)
// sont des secrets Supabase, jamais dans le dépôt. L'IA n'est appelée que via `generateJSON`.
import { createClient } from "npm:@supabase/supabase-js@2";
import { generateJSON } from "../_shared/ai/index.ts";
import { FoodRecord, handleReplaceMeal, PlanMealRecord, ProfileRecord } from "./handler.ts";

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

Deno.serve((req) =>
  handleReplaceMeal(req, {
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
    async loadFoods(jwt) {
      const { data, error } = await clientFor(jwt)
        .from("foods")
        .select("id,name,aisle,kcal_per_100g,protein_g_per_100g,carbs_g_per_100g,fat_g_per_100g")
        .order("id")
        .limit(5000);
      if (error) throw error;
      return (data ?? []) as FoodRecord[];
    },
    // Aucun nom en base (profiles n'en contient pas) : rien à ajouter à `forbidden` ;
    // l'e-mail est de toute façon refusé par `assertNoPersonalData`.
    generate: (prompt, schema) => generateJSON(prompt, schema, { forbidden: [] }),
    async replaceMeal(jwt, args) {
      const { data, error } = await clientFor(jwt).rpc("replace_meal", args);
      // L'erreur garde son `code` Postgres (P0002 introuvable, 55000 déjà remplacé).
      if (error) throw error;
      return Number(data);
    },
  })
);
