// Fonction serveur `delete-account` : supprime le compte de l'appelant.
//
// SUPABASE_URL et SUPABASE_SERVICE_ROLE_KEY sont fournies d'office par Supabase aux fonctions :
// aucun secret à créer, et la clé service role ne quitte jamais le serveur.
// `verify_jwt` reste activé (déploiement par défaut) ; le handler revérifie quand même le jeton.
import { createClient } from "npm:@supabase/supabase-js@2";
import { handleDeleteAccount } from "./handler.ts";

const url = Deno.env.get("SUPABASE_URL") ?? "";
const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

const admin = createClient(url, serviceRoleKey, {
  auth: { autoRefreshToken: false, persistSession: false },
});

Deno.serve((req) =>
  handleDeleteAccount(req, {
    async getUserId(jwt) {
      const { data, error } = await admin.auth.getUser(jwt);
      if (error || !data.user) return null;
      return data.user.id;
    },
    async deleteUser(id) {
      const { error } = await admin.auth.admin.deleteUser(id);
      if (error) throw error;
    },
  })
);
