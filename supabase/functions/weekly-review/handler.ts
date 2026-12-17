// Bilan hebdomadaire de l'appelant : ajustement automatique des calories (JAF-30).
//
// Logique pure, sans réseau : Supabase et l'IA sont injectés (voir `index.ts`).
// 1. POST uniquement (405), jeton `Authorization: Bearer …` obligatoire (401).
//    Corps : `{ "today": "yyyy-MM-dd" }` (jour local de l'iPhone), à ±1 jour de la date du
//    serveur, sinon 400.
// 2. Lectures avec le JETON DE L'APPELANT (RLS) : profil (colonnes métier, sans nom ni e-mail),
//    2 derniers bilans, pesées des 14 derniers jours. Dernier bilan il y a moins de 7 jours → 409
//    `review_too_soon`, SANS appel à l'IA.
// 3. Décision et chiffres calculés EN CODE (`_shared/nutrition/weekly-review.ts`, portage de
//    JafatanCore). Données insuffisantes → 200 avec un message fixe, rien n'est enregistré.
// 4. Message rédigé par l'IA via `generateJSON` avec uniquement des chiffres et la décision ;
//    message refusé (chiffres, longueur) ou IA en panne → texte de secours fixe en code.
//    « Trop rapide » 2 fois de suite en perte → conseil médical ajouté EN CODE.
// 5. Écriture via `apply_weekly_review` (client service_role, voir `index.ts`) : historique,
//    ajustement et poids du profil en une transaction ; la base revérifie les 7 jours et le pas.
// Ni le jeton ni les données du profil ne sont journalisés.

import { JSONSchema } from "../_shared/ai/types.ts";
import { bearerToken, isIsoDate, json, refuse } from "../_shared/http.ts";
import {
  ACTIVITY_LEVELS,
  BodyProfile,
  GOALS,
  makeBodyProfile,
  PACES,
  SEXES,
} from "../_shared/nutrition/targets.ts";
import {
  addDays,
  DayWeight,
  DECISIONS,
  evaluateWeeklyReview,
  nextReviewDay,
  PastWeeklyReview,
  WeeklyReviewOutcome,
} from "../_shared/nutrition/weekly-review.ts";
import {
  acceptMessage,
  buildWeeklyReviewPrompt,
  fallbackMessage,
  finalMessage,
  INSUFFICIENT_DATA_MESSAGE,
  WEEKLY_REVIEW_PROMPT_VERSION,
  WEEKLY_REVIEW_SCHEMA,
} from "../_shared/prompts/weekly-review.v1.ts";

/** Ligne `profiles` lue par la fonction (colonnes métier uniquement, sans nom ni e-mail). */
export interface ReviewProfileRecord {
  weight_kg: number | string;
  height_cm: number | string;
  age_years: number | string;
  sex: string;
  activity: string;
  goal: string;
  pace: string;
  calorie_adjustment_kcal: number | string | null;
}

/** Ligne `weekly_reviews` lue par la fonction (du plus récent au plus ancien). */
export interface ReviewRecord {
  reviewed_on: string;
  goal: string;
  change_kg: number | string | null;
  decision: string;
}

/** Ligne `weigh_ins` lue par la fonction. */
export interface WeighInRecord {
  measured_on: string;
  weight_kg: number | string;
}

/** Arguments de `apply_weekly_review`. */
export interface ApplyWeeklyReviewArgs {
  p_user_id: string;
  p_reviewed_on: string;
  p_goal: string;
  p_trend_kg: number;
  p_previous_trend_kg: number;
  p_change_kg: number;
  p_decision: string;
  p_delta_kcal: number;
  p_adjustment_after_kcal: number;
  p_calories_kcal: number;
  p_new_weight_kg: number;
  p_message: string;
}

/** Erreur d'enregistrement avec son code Postgres. */
export interface DatabaseError {
  code?: string;
}

export interface WeeklyReviewDeps {
  /** Identifiant de l'utilisateur du jeton, ou `null` si le jeton est invalide. */
  getUserId(jwt: string): Promise<string | null>;
  /** Profil de l'appelant (lu avec son jeton : RLS), ou `null`. */
  loadProfile(jwt: string, userId: string): Promise<ReviewProfileRecord | null>;
  /** Derniers bilans de l'appelant (RLS), du plus récent au plus ancien (`limit` au plus). */
  loadRecentReviews(jwt: string, limit: number): Promise<ReviewRecord[]>;
  /** Pesées de l'appelant (RLS) entre `from` et `to` inclus. */
  loadWeighIns(jwt: string, from: string, to: string): Promise<WeighInRecord[]>;
  /** Interface IA unique (`generateJSON`). */
  generate(prompt: string, schema: JSONSchema): Promise<unknown>;
  /** Enregistre le bilan (`apply_weekly_review`, client service_role). */
  applyReview(args: ApplyWeeklyReviewArgs): Promise<number>;
  /** Date du jour du serveur (injectable pour les tests). */
  now?: () => Date;
}

/** Écart accepté entre le jour de l'iPhone et le jour UTC du serveur (fuseaux). */
const MAX_DAY_SKEW = 1;

export async function handleWeeklyReview(req: Request, deps: WeeklyReviewDeps): Promise<Response> {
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
  const today = typeof body === "object" && body !== null && !Array.isArray(body)
    ? (body as Record<string, unknown>).today
    : undefined;
  if (!isIsoDate(today)) {
    return refuse(400, "bad_request", "today doit être une date au format yyyy-MM-dd.");
  }
  const serverDay = (deps.now ?? (() => new Date()))().toISOString().slice(0, 10);
  if (today < addDays(serverDay, -MAX_DAY_SKEW) || today > addDays(serverDay, MAX_DAY_SKEW)) {
    return refuse(400, "bad_request", "La date de ton iPhone semble incorrecte.");
  }

  // --- Profil (avant tout appel à l'IA) -----------------------------------------------------
  let profile: ReviewProfileRecord | null;
  try {
    profile = await deps.loadProfile(jwt, userId);
  } catch {
    console.error("weekly-review : lecture du profil impossible");
    return refuse(500, "internal", "Impossible de lire ton profil. Réessaie plus tard.");
  }
  if (!profile) {
    return refuse(422, "profile_missing", "Complète ton profil pour faire ton bilan.");
  }
  const parsed = parseProfile(profile);
  if (!parsed) {
    return refuse(422, "profile_invalid", "Ton profil est incomplet : mets-le à jour.");
  }
  const { body: bodyProfile, goal, pace, adjustmentKcal } = parsed;

  // --- Derniers bilans : un bilan au plus tous les 7 jours ---------------------------------
  let reviews: ReviewRecord[];
  let weighIns: WeighInRecord[];
  try {
    reviews = await deps.loadRecentReviews(jwt, 2);
    weighIns = await deps.loadWeighIns(jwt, addDays(today, -13), today);
  } catch {
    console.error("weekly-review : lecture des bilans ou des pesées impossible");
    return refuse(500, "internal", "Impossible de lire tes pesées. Réessaie plus tard.");
  }
  const last = reviews[0]?.reviewed_on;
  if (typeof last === "string" && today < nextReviewDay(last)) {
    return tooSoon(nextReviewDay(last));
  }

  // --- Calcul en code ----------------------------------------------------------------------
  const outcome = evaluateWeeklyReview({
    body: bodyProfile,
    goal,
    pace,
    adjustmentKcal,
    weighIns: toDayWeights(weighIns),
    today,
    previousReviews: toPastReviews(reviews),
  });

  if (outcome.decision === "insufficientData") {
    // Rien n'est enregistré : le bilan reste possible dès que les pesées sont là.
    return json(200, response(outcome, null, INSUFFICIENT_DATA_MESSAGE));
  }

  // --- Message (l'IA formule seulement ; secours fixe en code) -----------------------------
  let text: string | null = null;
  try {
    const raw = await deps.generate(
      buildWeeklyReviewPrompt({ goal, outcome }),
      WEEKLY_REVIEW_SCHEMA,
    );
    text = acceptMessage(raw);
  } catch {
    // IA indisponible, JSON invalide ou donnée personnelle détectée : texte de secours.
    text = null;
  }
  const message = finalMessage(text ?? fallbackMessage(goal, outcome), outcome);

  // --- Enregistrement ------------------------------------------------------------------------
  try {
    await deps.applyReview({
      p_user_id: userId,
      p_reviewed_on: today,
      p_goal: goal,
      p_trend_kg: outcome.trendKg as number,
      p_previous_trend_kg: outcome.previousTrendKg as number,
      p_change_kg: outcome.changeKg as number,
      p_decision: outcome.decision,
      p_delta_kcal: outcome.deltaKcal,
      p_adjustment_after_kcal: outcome.adjustmentAfterKcal,
      p_calories_kcal: outcome.caloriesAfterKcal,
      p_new_weight_kg: outcome.newWeightKg as number,
      p_message: message,
    });
  } catch (error) {
    const code = (error as DatabaseError | null)?.code;
    if (code === "55000" || code === "23505") return tooSoon(null);
    if (code === "40001") {
      return refuse(409, "profile_changed", "Ton profil vient de changer : relance ton bilan.");
    }
    console.error("weekly-review : échec de l'enregistrement du bilan");
    return refuse(500, "internal", "L'enregistrement de ton bilan a échoué. Réessaie plus tard.");
  }

  return json(200, response(outcome, today, message));
}

function response(o: WeeklyReviewOutcome, reviewedOn: string | null, message: string) {
  return {
    decision: o.decision,
    reviewed_on: reviewedOn,
    trend_kg: o.trendKg,
    change_kg: o.changeKg,
    delta_kcal: o.deltaKcal,
    adjustment_kcal: o.adjustmentAfterKcal,
    calories_kcal: o.caloriesAfterKcal,
    message,
    prompt_version: WEEKLY_REVIEW_PROMPT_VERSION,
  };
}

function tooSoon(next: string | null): Response {
  return json(409, {
    code: "review_too_soon",
    error: "Ton dernier bilan date de moins de 7 jours : patiente encore un peu !",
    next_review_on: next,
  });
}

/** Profil revalidé (bornes de `BodyProfile`, énumérations), ou `null`. */
export function parseProfile(p: ReviewProfileRecord) {
  const { sex, activity, goal, pace } = p;
  if (
    !includes(SEXES, sex) || !includes(ACTIVITY_LEVELS, activity) || !includes(GOALS, goal) ||
    !includes(PACES, pace)
  ) {
    return null;
  }
  let body: BodyProfile;
  try {
    body = makeBodyProfile({
      weightKg: Number(p.weight_kg),
      heightCm: Number(p.height_cm),
      ageYears: Number(p.age_years),
      sex,
      activity,
    });
  } catch {
    return null;
  }
  const adjustmentKcal = Number(p.calorie_adjustment_kcal ?? 0);
  return { body, goal, pace, adjustmentKcal: Number.isFinite(adjustmentKcal) ? adjustmentKcal : 0 };
}

export function toDayWeights(rows: readonly WeighInRecord[]): DayWeight[] {
  return rows
    .map((r) => ({ day: r.measured_on, weightKg: Number(r.weight_kg) }))
    .filter((w) => isIsoDate(w.day) && Number.isFinite(w.weightKg) && w.weightKg > 0);
}

export function toPastReviews(rows: readonly ReviewRecord[]): PastWeeklyReview[] {
  const past: PastWeeklyReview[] = [];
  for (const r of rows) {
    if (!includes(GOALS, r.goal) || !includes(DECISIONS, r.decision)) continue;
    const change = r.change_kg === null ? null : Number(r.change_kg);
    past.push({
      goal: r.goal,
      changeKg: change !== null && Number.isFinite(change) ? change : null,
      decision: r.decision,
    });
  }
  return past;
}

function includes<T extends string>(list: readonly T[], value: unknown): value is T {
  return typeof value === "string" && (list as readonly string[]).includes(value);
}
