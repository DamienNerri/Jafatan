// Suppression du compte de l'appelant (et, par cascade, de toutes ses données).
//
// Logique pure, sans réseau : les accès à Supabase Auth sont injectés (voir `index.ts`).
// Règles :
// - seule la méthode POST est acceptée (405 sinon) ;
// - sans en-tête `Authorization: Bearer <jeton>` ou avec un jeton invalide : 401 ;
// - l'identifiant supprimé vient UNIQUEMENT du jeton : le corps de la requête n'est jamais lu,
//   donc personne ne peut supprimer le compte de quelqu'un d'autre ;
// - erreur pendant la suppression : 500 avec un message générique (aucun détail interne).
// Ni le jeton ni l'e-mail ne sont journalisés.

export interface DeleteAccountDeps {
  /** Identifiant de l'utilisateur du jeton, ou `null` si le jeton est invalide ou expiré. */
  getUserId(jwt: string): Promise<string | null>;
  /** Supprime l'utilisateur d'`auth.users` ; la cascade efface ses lignes (profiles, weigh_ins…). */
  deleteUser(id: string): Promise<void>;
}

const JSON_HEADERS = { "Content-Type": "application/json; charset=utf-8" };

function json(status: number, body: Record<string, unknown>, extra?: HeadersInit): Response {
  const headers = new Headers(JSON_HEADERS);
  if (extra) new Headers(extra).forEach((value, key) => headers.set(key, value));
  return new Response(JSON.stringify(body), { status, headers });
}

/** Jeton du `Authorization: Bearer …`, ou `null` s'il est absent ou mal formé. */
export function bearerToken(req: Request): string | null {
  const header = req.headers.get("Authorization");
  if (!header) return null;
  const match = /^Bearer\s+(\S+)\s*$/i.exec(header);
  return match ? match[1] : null;
}

export async function handleDeleteAccount(
  req: Request,
  deps: DeleteAccountDeps,
): Promise<Response> {
  if (req.method !== "POST") {
    return json(405, { error: "Méthode non autorisée" }, { Allow: "POST" });
  }

  const jwt = bearerToken(req);
  if (!jwt) {
    return json(401, { error: "Non authentifié" });
  }

  let userId: string | null;
  try {
    userId = await deps.getUserId(jwt);
  } catch {
    userId = null;
  }
  if (!userId) {
    return json(401, { error: "Non authentifié" });
  }

  try {
    await deps.deleteUser(userId);
  } catch {
    console.error("delete-account : échec de la suppression du compte");
    return json(500, { error: "La suppression a échoué. Réessaie plus tard." });
  }

  return json(200, { deleted: true });
}
