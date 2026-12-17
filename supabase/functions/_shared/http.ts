// Petits outils HTTP partagés par les fonctions serveur (réponses JSON, jeton, dates).

const JSON_HEADERS = { "Content-Type": "application/json; charset=utf-8" };

export function json(status: number, body: Record<string, unknown>, extra?: HeadersInit): Response {
  const headers = new Headers(JSON_HEADERS);
  if (extra) new Headers(extra).forEach((value, key) => headers.set(key, value));
  return new Response(JSON.stringify(body), { status, headers });
}

/** Réponse d'erreur `{ code, error }` : `code` stable pour l'app, `error` lisible en français. */
export function refuse(status: number, code: string, error: string): Response {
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
