// Fonction serveur `generate-workout-plan` : génère et enregistre le programme sportif de la
// semaine de l'appelant (JAF-28).
//
// Aucune clé service role ici : toutes les lectures et l'écriture passent par le client Supabase
// créé avec le JETON DE L'APPELANT (RLS appliquée). SUPABASE_URL et SUPABASE_ANON_KEY sont
// fournies d'office par Supabase aux fonctions ; MISTRAL_API_KEY (et GEMINI_API_KEY, facultative)
// sont des secrets Supabase, jamais dans le dépôt. L'IA n'est appelée que via `generateJSON`.
import { createClient } from "npm:@supabase/supabase-js@2";
import { generateJSON } from "../_shared/ai/index.ts";
import { handleGenerateWorkoutPlan, PlanExistsError, SportProfileRecord } from "./handler.ts";

const url = Deno.env.get("SUPABASE_URL") ?? "";
const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";

function clientFor(jwt: string) {
  return createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${jwt}` } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
}

Deno.serve((req) =>
  handleGenerateWorkoutPlan(req, {
    async getUserId(jwt) {
      const { data, error } = await clientFor(jwt).auth.getUser(jwt);
      if (error || !data.user) return null;
      return data.user.id;
    },
    async loadProfile(jwt, userId) {
      const { data, error } = await clientFor(jwt)
        .from("profiles")
        .select("goal,pace,sport_preferences")
        .eq("id", userId)
        .maybeSingle();
      if (error) throw error;
      return (data as SportProfileRecord | null) ?? null;
    },
    async hasPlan(jwt, weekStart) {
      // RLS : seuls les programmes de l'appelant sont visibles.
      const { data, error } = await clientFor(jwt)
        .from("workout_plans")
        .select("id")
        .eq("week_start", weekStart)
        .limit(1);
      if (error) throw error;
      return (data ?? []).length > 0;
    },
    // Aucun nom en base (profiles n'en contient pas) : rien à ajouter à `forbidden` ;
    // l'e-mail est de toute façon refusé par `assertNoPersonalData`.
    generate: (prompt, schema) => generateJSON(prompt, schema, { forbidden: [] }),
    async createWorkoutPlan(jwt, args) {
      const { data, error } = await clientFor(jwt).rpc("create_workout_plan", args);
      // 23505 : contrainte unique (user_id, week_start), programme créé entre-temps.
      if (error?.code === "23505") throw new PlanExistsError();
      if (error) throw error;
      return Number(data);
    },
  })
);
