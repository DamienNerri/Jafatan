// Génération du programme sportif de la semaine de l'appelant (IA + contrôle en code, JAF-28).
//
// Logique pure, sans réseau : Supabase et l'IA sont injectés (voir `index.ts`).
// 1. POST uniquement (405), jeton `Authorization: Bearer …` obligatoire (401).
//    Corps : `week_start` = un lundi au format yyyy-MM-dd, sinon 400.
// 2. Profil de l'appelant lu avec SON jeton (RLS), colonnes goal, pace, sport_preferences
//    seulement. Préférences sport revalidées ici : absentes ou illisibles → 422
//    `sport_preferences_missing`, SANS appel à l'IA.
// 3. Semaine planifiée en code : activités fixes placées à leur jour (jamais demandées à l'IA),
//    au moins un jour de repos (sinon 422 `no_rest_day`), séances à générer plafonnées si besoin
//    (`sessions_capped`). Programme déjà existant pour la semaine → 409 `plan_exists`.
// 4. Prompt versionné, sans nom, e-mail ni identifiant ; textes libres dans un bloc de données.
// 5. Contrôle en code de la réponse ; si refus : UNE nouvelle demande listant les problèmes,
//    puis 422 `plan_invalid`. IA indisponible : 503.
// 6. Enregistrement en une transaction (`create_workout_plan`, RLS de l'appelant) ; 200.
// Ni le jeton ni les préférences ne sont journalisés.

import {
  AIInvalidJSONError,
  AIPersonalDataError,
  AIUnavailableError,
  JSONSchema,
} from "../_shared/ai/types.ts";
import { validate } from "../_shared/ai/validate.ts";
import { bearerToken, isIsoDate, json, refuse } from "../_shared/http.ts";
import { GOALS, PACES } from "../_shared/nutrition/targets.ts";
import {
  buildRetryPrompt,
  buildWorkoutPlanPrompt,
  WORKOUT_PLAN_PROMPT_VERSION,
} from "../_shared/prompts/workout-plan.v1.ts";
import { parseSportPreferences } from "../_shared/sport/sport-preferences.ts";
import {
  checkPlan,
  isMonday,
  planWeek,
  WeekPlan,
  WorkoutPlanContext,
} from "../_shared/workout-plan/check.ts";
import {
  durationRange,
  MAX_EXERCISES_PER_SESSION,
  MAX_SETS_PER_EXERCISE,
  MAX_SETS_PER_SESSION,
} from "../_shared/workout-plan/limits.ts";
import {
  normalizeDraft,
  WORKOUT_PLAN_SCHEMA,
  WorkoutPlanDraft,
} from "../_shared/workout-plan/schema.ts";

export { bearerToken, isIsoDate } from "../_shared/http.ts";

/** Ligne `profiles` lue par la fonction (colonnes métier uniquement, sans nom ni e-mail). */
export interface SportProfileRecord {
  goal: string;
  pace: string;
  sport_preferences: unknown;
}

export interface RpcExercise {
  name: string;
  sets: number;
  reps: number;
  rest_seconds: number;
  load_kg?: number;
}

export interface RpcWorkout {
  date: string;
  kind: "strength" | "cardio" | "mobility" | "fixed_activity";
  duration_minutes: number;
  fixed_activity_name?: string;
  exercises: RpcExercise[];
}

export interface CreateWorkoutPlanArgs {
  p_week_start: string;
  p_workouts: RpcWorkout[];
}

/** Levée par `createWorkoutPlan` quand un programme existe déjà pour la semaine (23505). */
export class PlanExistsError extends Error {
  constructor() {
    super("Un programme existe déjà pour cette semaine.");
    this.name = "PlanExistsError";
  }
}

export interface GenerateWorkoutPlanDeps {
  /** Identifiant de l'utilisateur du jeton, ou `null` si le jeton est invalide. */
  getUserId(jwt: string): Promise<string | null>;
  /** Profil de l'appelant (lu avec son jeton : RLS), ou `null` s'il n'existe pas. */
  loadProfile(jwt: string, userId: string): Promise<SportProfileRecord | null>;
  /** Vrai si l'appelant a déjà un programme pour cette semaine (lu avec son jeton). */
  hasPlan(jwt: string, weekStart: string): Promise<boolean>;
  /** Interface IA unique (`generateJSON`). */
  generate(prompt: string, schema: JSONSchema): Promise<unknown>;
  /** Enregistre le programme en une transaction ; renvoie son identifiant. */
  createWorkoutPlan(jwt: string, args: CreateWorkoutPlanArgs): Promise<number>;
}

const PLAN_EXISTS = [409, "plan_exists", "Tu as déjà un programme pour cette semaine."] as const;

export async function handleGenerateWorkoutPlan(
  req: Request,
  deps: GenerateWorkoutPlanDeps,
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
  const weekStart = (body as Record<string, unknown>).week_start;
  if (!isIsoDate(weekStart) || !isMonday(weekStart)) {
    return refuse(400, "bad_request", "week_start doit être un lundi au format yyyy-MM-dd.");
  }

  // --- Profil et préférences (avant tout appel à l'IA) ------------------------------------
  let profile: SportProfileRecord | null;
  try {
    profile = await deps.loadProfile(jwt, userId);
  } catch {
    console.error("generate-workout-plan : lecture du profil impossible");
    return refuse(500, "internal", "Impossible de lire ton profil. Réessaie plus tard.");
  }
  if (!profile) {
    return refuse(422, "profile_missing", "Complète ton profil pour générer ton programme.");
  }
  const { goal, pace } = profile;
  if (!includes(GOALS, goal) || !includes(PACES, pace)) {
    return refuse(422, "profile_invalid", "Ton profil est incomplet : mets-le à jour.");
  }
  const prefs = parseSportPreferences(profile.sport_preferences);
  if (!prefs) {
    return refuse(
      422,
      "sport_preferences_missing",
      "Renseigne tes préférences sport pour générer ton programme.",
    );
  }

  const week = planWeek(prefs, weekStart);
  if (!week) {
    return refuse(
      422,
      "no_rest_day",
      "Tes activités fixes occupent les 7 jours : garde au moins un jour de repos.",
    );
  }

  try {
    if (await deps.hasPlan(jwt, weekStart)) return refuse(...PLAN_EXISTS);
  } catch {
    console.error("generate-workout-plan : lecture des programmes impossible");
    return refuse(500, "internal", "Impossible de lire tes programmes. Réessaie plus tard.");
  }

  const ctx: WorkoutPlanContext = {
    weekStart,
    level: prefs.level,
    sessionMinutes: prefs.sessionMinutes,
    week,
    dislikedExercises: prefs.dislikedExercises,
  };

  // --- IA (2 demandes au plus) puis contrôle en code ---------------------------------------
  let accepted: WorkoutPlanDraft | null;
  if (week.sessionsToGenerate === 0) {
    // Un seul jour libre, gardé pour le repos : seules les activités fixes sont enregistrées.
    accepted = { workouts: [] };
  } else {
    const duration = durationRange(prefs.sessionMinutes);
    const prompt = buildWorkoutPlanPrompt({
      goal,
      pace,
      level: prefs.level,
      equipment: prefs.equipment,
      sessions: week.sessionsToGenerate,
      duration: { target: prefs.sessionMinutes, ...duration },
      freeDates: week.freeDates,
      fixedDates: week.fixed.map((f) => f.date),
      limits: {
        maxSetsPerSession: MAX_SETS_PER_SESSION[prefs.level],
        maxSetsPerExercise: MAX_SETS_PER_EXERCISE,
        maxExercisesPerSession: MAX_EXERCISES_PER_SESSION,
      },
      untrusted: {
        dislikedExercises: prefs.dislikedExercises,
        injuries: prefs.injuries,
        fixedActivities: week.fixed,
      },
    });

    const attempts: Attempt[] = [];
    try {
      attempts.push(await attempt(deps, prompt, ctx));
      if (!isValid(attempts[0])) {
        const retry = buildRetryPrompt(prompt, attempts[0].problems);
        attempts.push(await attempt(deps, retry, ctx));
      }
    } catch (error) {
      if (error instanceof AIUnavailableError) {
        return refuse(
          503,
          "ai_unavailable",
          "Le coach est momentanément indisponible. Réessaie dans quelques minutes.",
        );
      }
      if (error instanceof AIPersonalDataError) {
        return refuse(
          422,
          "personal_data",
          "Tes préférences sport contiennent une donnée personnelle (adresse e-mail) : retire-la.",
        );
      }
      console.error("generate-workout-plan : erreur inattendue pendant la génération");
      return refuse(500, "internal", "La génération a échoué. Réessaie plus tard.");
    }
    accepted = attempts.find(isValid)?.draft ?? null;
  }
  if (!accepted) {
    return refuse(
      422,
      "plan_invalid",
      "Impossible de composer un programme qui respecte toutes tes contraintes. Réessaie dans un moment.",
    );
  }

  // --- Enregistrement ---------------------------------------------------------------------
  try {
    const planId = await deps.createWorkoutPlan(jwt, toRpcArgs(accepted, weekStart, week));
    return json(200, {
      plan_id: planId,
      prompt_version: WORKOUT_PLAN_PROMPT_VERSION,
      sessions_capped: week.capped,
    });
  } catch (error) {
    if (error instanceof PlanExistsError) return refuse(...PLAN_EXISTS);
    console.error("generate-workout-plan : échec de l'enregistrement du programme");
    return refuse(500, "internal", "L'enregistrement du programme a échoué. Réessaie plus tard.");
  }
}

interface Attempt {
  draft: WorkoutPlanDraft | null;
  problems: string[];
}

function isValid(a: Attempt): boolean {
  return a.draft !== null && a.problems.length === 0;
}

async function attempt(
  deps: GenerateWorkoutPlanDeps,
  prompt: string,
  ctx: WorkoutPlanContext,
): Promise<Attempt> {
  let raw: unknown;
  try {
    raw = await deps.generate(prompt, WORKOUT_PLAN_SCHEMA);
  } catch (error) {
    if (error instanceof AIInvalidJSONError) {
      return { draft: null, problems: ["Réponse non conforme au format JSON demandé."] };
    }
    throw error;
  }
  // Revalidation locale (ne fait pas confiance au fournisseur ni à un double de test).
  const schemaProblems = validate(raw, WORKOUT_PLAN_SCHEMA);
  if (schemaProblems.length > 0) return { draft: null, problems: schemaProblems.slice(0, 10) };
  const draft = normalizeDraft(raw as WorkoutPlanDraft);
  return { draft, problems: checkPlan(draft, ctx).problems };
}

/** Lignes envoyées à `create_workout_plan` : activités fixes (code) puis séances générées. */
export function toRpcArgs(
  draft: WorkoutPlanDraft,
  weekStart: string,
  week: WeekPlan,
): CreateWorkoutPlanArgs {
  const fixed: RpcWorkout[] = week.fixed.map((f) => ({
    date: f.date,
    kind: "fixed_activity",
    duration_minutes: f.minutes,
    fixed_activity_name: f.name,
    exercises: [],
  }));
  const generated: RpcWorkout[] = draft.workouts.map((w) => ({
    date: w.date,
    kind: w.kind,
    duration_minutes: w.duration_minutes,
    exercises: w.exercises.map((e) => ({ ...e })),
  }));
  const workouts = [...fixed, ...generated].sort((a, b) => a.date.localeCompare(b.date));
  return { p_week_start: weekStart, p_workouts: workouts };
}

function includes<T extends string>(list: readonly T[], value: unknown): value is T {
  return typeof value === "string" && (list as readonly string[]).includes(value);
}
