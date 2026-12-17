// Fonction serveur `weekly-review` : bilan hebdomadaire et ajustement des calories (JAF-30).
//
// Lectures : client Supabase créé avec le JETON DE L'APPELANT (RLS appliquée).
// Écriture : client service_role, UNIQUEMENT pour appeler `apply_weekly_review`. Pourquoi :
// l'ajustement calorique (profiles.calorie_adjustment_kcal) et l'historique (weekly_reviews) sont
// des garde-fous santé que l'utilisateur ne doit pas pouvoir modifier lui-même ; authenticated n'a
// donc aucun droit d'écriture dessus, et `apply_weekly_review` n'est exécutable que par
// service_role. L'identifiant passé est celui vérifié depuis le jeton de l'appelant
// (`auth.getUser`), jamais lu dans le corps de la requête.
// SUPABASE_URL, SUPABASE_ANON_KEY et SUPABASE_SERVICE_ROLE_KEY sont fournies d'office par Supabase
// aux fonctions : aucun secret à créer, et la clé service role ne quitte jamais le serveur.
// MISTRAL_API_KEY (et GEMINI_API_KEY, facultative) sont des secrets Supabase, jamais dans le dépôt.
import { createClient } from "npm:@supabase/supabase-js@2";
import { generateJSON } from "../_shared/ai/index.ts";
import { handleWeeklyReview, ReviewProfileRecord, ReviewRecord, WeighInRecord } from "./handler.ts";

const url = Deno.env.get("SUPABASE_URL") ?? "";
const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

function clientFor(jwt: string) {
  return createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${jwt}` } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
}

const admin = createClient(url, serviceRoleKey, {
  auth: { autoRefreshToken: false, persistSession: false },
});

Deno.serve((req) =>
  handleWeeklyReview(req, {
    async getUserId(jwt) {
      const { data, error } = await clientFor(jwt).auth.getUser(jwt);
      if (error || !data.user) return null;
      return data.user.id;
    },
    async loadProfile(jwt, userId) {
      const { data, error } = await clientFor(jwt)
        .from("profiles")
        .select("weight_kg,height_cm,age_years,sex,activity,goal,pace,calorie_adjustment_kcal")
        .eq("id", userId)
        .maybeSingle();
      if (error) throw error;
      return (data as ReviewProfileRecord | null) ?? null;
    },
    async loadRecentReviews(jwt, limit) {
      const { data, error } = await clientFor(jwt)
        .from("weekly_reviews")
        .select("reviewed_on,goal,change_kg,decision")
        .order("reviewed_on", { ascending: false })
        .limit(limit);
      if (error) throw error;
      return (data ?? []) as ReviewRecord[];
    },
    async loadWeighIns(jwt, from, to) {
      const { data, error } = await clientFor(jwt)
        .from("weigh_ins")
        .select("measured_on,weight_kg")
        .gte("measured_on", from)
        .lte("measured_on", to)
        .order("measured_on");
      if (error) throw error;
      return (data ?? []) as WeighInRecord[];
    },
    // Le prompt ne contient que des chiffres et la décision (aucun texte libre ni nom) ;
    // l'e-mail est de toute façon refusé par `assertNoPersonalData`.
    generate: (prompt, schema) => generateJSON(prompt, schema, { forbidden: [] }),
    async applyReview(args) {
      const { data, error } = await admin.rpc("apply_weekly_review", args);
      // L'erreur garde son `code` Postgres (55000 trop tôt, 40001 objectif changé).
      if (error) throw error;
      return Number(data);
    },
  })
);
