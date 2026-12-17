// Fonction serveur `generate-meal-plan` : génère et enregistre le plan de repas de l'appelant.
//
// Aucune clé service role ici : toutes les lectures et l'écriture passent par le client Supabase
// créé avec le JETON DE L'APPELANT (RLS appliquée). SUPABASE_URL et SUPABASE_ANON_KEY sont
// fournies d'office par Supabase aux fonctions ; MISTRAL_API_KEY (et GEMINI_API_KEY, facultative)
// sont des secrets Supabase, jamais dans le dépôt. L'IA n'est appelée que via `generateJSON`.
import { createClient } from "npm:@supabase/supabase-js@2";
import { generateJSON } from "../_shared/ai/index.ts";
import { FoodRecord, handleGenerateMealPlan, ProfileRecord } from "./handler.ts";

const url = Deno.env.get("SUPABASE_URL") ?? "";
const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";

function clientFor(jwt: string) {
  return createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${jwt}` } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
}

Deno.serve((req) =>
  handleGenerateMealPlan(req, {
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
    async createMealPlan(jwt, args) {
      const { data, error } = await clientFor(jwt).rpc("create_meal_plan", args);
      if (error) throw error;
      return Number(data);
    },
  })
);
