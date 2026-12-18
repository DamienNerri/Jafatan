// Ajustement des séances restantes de la semaine après le ressenti d'une séance (JAF-32).
//
// Logique pure, sans réseau : Supabase et l'IA sont injectés (voir `index.ts`).
// 1. POST uniquement (405), jeton `Authorization: Bearer …` obligatoire (401).
//    Corps : `{ workout_id }` (entier positif) seul, sinon 400.
// 2. Séance source lue avec le jeton de l'appelant (RLS) : introuvable → 404 ; pas encore
//    terminée → 422 `workout_not_done` ; ressenti absent → 422 `feedback_missing` ; déjà ajustée
//    → 409 `adjustment_exists`. Le commentaire libre du ressenti n'est JAMAIS lu.
// 3. Direction décidée en code (`decideDirection`) : douleur > séance dure > séance facile >
//    rien ; une seule hausse par programme. Rien à faire ou aucune séance restante → journal
//    `none`, sans IA.
// 4. Prompt versionné, sans nom, e-mail, identifiant de compte ni commentaire ; textes libres
//    dans le bloc de données. Contrôle en code (`checkAdjustment`) ; refus → UNE nouvelle
//    demande, puis repli en code (`fallbackAdjustment`). IA indisponible → même repli.
// 5. Enregistrement en une transaction (`apply_workout_adjustment`, RLS de l'appelant) ; 200
//    `{ direction, adjusted_count, health_message? }`. Douleur → message de prudence fixé en code, fidèle à ce qui a été fait.
// Ni le jeton ni les ressentis ne sont journalisés.

import {
  AIInvalidJSONError,
  AIPersonalDataError,
  AIUnavailableError,
  JSONSchema,
} from "../_shared/ai/types.ts";
import { validate } from "../_shared/ai/validate.ts";
import { bearerToken, json, refuse } from "../_shared/http.ts";
import { GOALS } from "../_shared/nutrition/targets.ts";
import {
  ADJUST_WORKOUTS_PROMPT_VERSION,
  buildAdjustRetryPrompt,
  buildAdjustWorkoutsPrompt,
} from "../_shared/prompts/adjust-workouts.v1.ts";
import { parseSportPreferences } from "../_shared/sport/sport-preferences.ts";
import {
  AdjustableWorkout,
  AdjustContext,
  AdjustDirection,
  ADJUSTMENT_SCHEMA,
  AdjustmentDraft,
  changedWorkouts,
  checkAdjustment,
  decideDirection,
  DoneSetRecord,
  fallbackAdjustment,
  FeedbackRecord,
  normalizeAdjustment,
  painHealthMessage,
  remainingWorkouts,
  removedPainfulCount,
  toAdjustable,
  WorkoutRecord,
} from "../_shared/workout-plan/adjust.ts";
import {
  DELOAD_PERCENT,
  MAX_EXERCISES_PER_SESSION,
  MAX_SETS_PER_EXERCISE,
  MAX_SETS_PER_SESSION,
  MAX_WEEKLY_PROGRESSION_PERCENT,
} from "../_shared/workout-plan/limits.ts";

export { bearerToken } from "../_shared/http.ts";

/** Ligne `profiles` lue par la fonction (colonnes métier uniquement, sans nom ni e-mail). */
export interface SportProfileRecord {
  goal: string;
  pace: string;
  sport_preferences: unknown;
}

/** Tout ce qu'il faut pour ajuster, lu avec le jeton de l'appelant (RLS). */
export interface AdjustSourceRecord {
  plan_id: number;
  /** Séance terminée. */
  workout: WorkoutRecord;
  /** Séries faites de cette séance. */
  sets: DoneSetRecord[];
  /** Ressenti, SANS commentaire ; `null` s'il n'est pas encore enregistré. */
  feedback: FeedbackRecord | null;
  /** Toutes les séances du programme (source comprise), avec leurs exercices. */
  plan_workouts: WorkoutRecord[];
  /** Ajustements déjà journalisés pour ce programme. */
  adjustments: { source_workout_id: number; direction: string }[];
}

export interface ApplyAdjustmentArgs {
  p_source_workout_id: number;
  p_direction: AdjustDirection;
  p_prompt_version: string | null;
  p_workouts: AdjustableWorkout[];
}

/** Levée par `applyAdjustment` quand la séance a déjà été ajustée (23505). */
export class AdjustmentExistsError extends Error {
  constructor() {
    super("Cette séance a déjà été ajustée.");
    this.name = "AdjustmentExistsError";
  }
}

export interface AdjustWorkoutsDeps {
  /** Identifiant de l'utilisateur du jeton, ou `null` si le jeton est invalide. */
  getUserId(jwt: string): Promise<string | null>;
  /** Profil de l'appelant (lu avec son jeton : RLS), ou `null` s'il n'existe pas. */
  loadProfile(jwt: string, userId: string): Promise<SportProfileRecord | null>;
  /** Séance source et son programme (lus avec le jeton : RLS), ou `null` si introuvable. */
  loadSource(jwt: string, workoutId: number): Promise<AdjustSourceRecord | null>;
  /** Interface IA unique (`generateJSON`). */
  generate(prompt: string, schema: JSONSchema): Promise<unknown>;
  /** Journalise et applique l'ajustement en une transaction. */
  applyAdjustment(jwt: string, args: ApplyAdjustmentArgs): Promise<void>;
}

const ADJUSTMENT_EXISTS = [
  409,
  "adjustment_exists",
  "Tes prochaines séances ont déjà été ajustées après celle-ci.",
] as const;

export async function handleAdjustWorkouts(
  req: Request,
  deps: AdjustWorkoutsDeps,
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
  const workoutId = (body as Record<string, unknown>).workout_id;
  if (typeof workoutId !== "number" || !Number.isSafeInteger(workoutId) || workoutId <= 0) {
    return refuse(400, "bad_request", "workout_id doit être un entier positif.");
  }

  // --- Séance source, ressenti, programme (avant tout appel à l'IA) -----------------------
  let source: AdjustSourceRecord | null;
  let profile: SportProfileRecord | null;
  try {
    source = await deps.loadSource(jwt, workoutId);
    profile = source ? await deps.loadProfile(jwt, userId) : null;
  } catch {
    console.error("adjust-workouts : lecture de la séance impossible");
    return refuse(500, "internal", "Impossible de lire ta séance. Réessaie plus tard.");
  }
  if (!source) return refuse(404, "workout_not_found", "Séance introuvable.");
  if (source.workout.status !== "done") {
    return refuse(422, "workout_not_done", "Termine ta séance avant de l'ajuster.");
  }
  if (!source.feedback) {
    return refuse(422, "feedback_missing", "Donne d'abord ton ressenti sur la séance.");
  }
  if (source.adjustments.some((a) => a.source_workout_id === workoutId)) {
    return refuse(...ADJUSTMENT_EXISTS);
  }
  const prefs = profile ? parseSportPreferences(profile.sport_preferences) : null;
  if (!profile || !includes(GOALS, profile.goal) || !prefs) {
    return refuse(
      422,
      "sport_preferences_missing",
      "Renseigne tes préférences sport pour ajuster ton programme.",
    );
  }

  const src = source;
  const feedback = source.feedback;
  const planAlreadyIncreased = source.adjustments.some((a) => a.direction === "up");
  const decided = decideDirection(
    feedback,
    source.workout.exercises,
    source.sets,
    planAlreadyIncreased,
  );
  const remaining = remainingWorkouts(source.workout, source.plan_workouts);
  const current = remaining.map(toAdjustable);
  const painIds = new Set(feedback.pain_exercise_ids ?? []);
  const painfulExercises = source.workout.exercises
    .filter((e) => painIds.has(e.id))
    .map((e) => e.exercise_name);

  // --- Proposition (IA puis contrôle en code, ou repli en code) ----------------------------
  let applied: AdjustmentDraft | null = null;
  let promptVersion: string | null = null;
  if (decided !== "none" && current.length > 0) {
    const ctx: AdjustContext = {
      direction: decided,
      level: prefs.level,
      dislikedExercises: prefs.dislikedExercises,
      painfulExercises,
    };
    const prompt = buildAdjustWorkoutsPrompt({
      goal: profile.goal,
      level: prefs.level,
      equipment: prefs.equipment,
      direction: decided,
      feedback: {
        difficulty: feedback.difficulty,
        fatigue: feedback.fatigue,
        enjoyment: feedback.enjoyment,
      },
      performed: [...source.workout.exercises]
        .sort((a, b) => a.position - b.position)
        .map((e) => ({
          name: e.exercise_name,
          plannedSets: e.sets,
          plannedReps: e.reps,
          plannedLoadKg: e.planned_load_kg === null ? null : Number(e.planned_load_kg),
          doneReps: src.sets
            .filter((s) => s.workout_exercise_id === e.id)
            .sort((a, b) => a.set_number - b.set_number)
            .map((s) => s.reps_done),
        })),
      painfulExercises,
      remaining: remaining.map((w, i) => ({
        ...current[i],
        date: w.scheduled_on,
        kind: w.kind,
        duration_minutes: w.duration_minutes,
      })),
      limits: {
        progressionPercent: MAX_WEEKLY_PROGRESSION_PERCENT,
        deloadPercent: DELOAD_PERCENT,
        maxSetsPerSession: MAX_SETS_PER_SESSION[prefs.level],
        maxSetsPerExercise: MAX_SETS_PER_EXERCISE,
        maxExercisesPerSession: MAX_EXERCISES_PER_SESSION,
      },
      untrusted: {
        painArea: feedback.pain ? feedback.pain_area : null,
        dislikedExercises: prefs.dislikedExercises,
        injuries: prefs.injuries,
      },
    });

    try {
      const first = await attempt(deps, prompt, current, ctx);
      const second = isValid(first)
        ? null
        : await attempt(deps, buildAdjustRetryPrompt(prompt, first.problems), current, ctx);
      const accepted = [first, second].find((a) => a !== null && isValid(a));
      if (accepted?.draft) {
        applied = accepted.draft;
        promptVersion = ADJUST_WORKOUTS_PROMPT_VERSION;
      }
    } catch (error) {
      // IA indisponible, ou donnée personnelle dans la zone de douleur : repli en code.
      if (!(error instanceof AIUnavailableError) && !(error instanceof AIPersonalDataError)) {
        console.error("adjust-workouts : erreur inattendue pendant l'ajustement");
        return refuse(500, "internal", "L'ajustement a échoué. Réessaie plus tard.");
      }
    }
    if (!applied) applied = fallbackAdjustment(current, ctx);
  }

  const changed = applied ? changedWorkouts(applied, current) : [];
  // Aucune modification (rien à faire, hausse sans proposition valable) : journal « none »,
  // la hausse de la semaine reste disponible.
  const direction: AdjustDirection = changed.length > 0 || decided === "pain" ? decided : "none";

  // --- Enregistrement ---------------------------------------------------------------------
  try {
    await deps.applyAdjustment(jwt, {
      p_source_workout_id: workoutId,
      p_direction: direction,
      p_prompt_version: changed.length > 0 ? promptVersion : null,
      p_workouts: changed,
    });
  } catch (error) {
    if (error instanceof AdjustmentExistsError) return refuse(...ADJUSTMENT_EXISTS);
    console.error("adjust-workouts : échec de l'enregistrement de l'ajustement");
    return refuse(
      500,
      "internal",
      "L'enregistrement de l'ajustement a échoué. Réessaie plus tard.",
    );
  }

  const response: Record<string, unknown> = { direction, adjusted_count: changed.length };
  if (feedback.pain) {
    // Le message ne décrit que ce qui a vraiment été fait (retrait, adaptation ou rien).
    response.health_message = painHealthMessage(
      removedPainfulCount(current, applied, painfulExercises),
      changed.length,
    );
  }
  return json(200, response);
}

interface Attempt {
  draft: AdjustmentDraft | null;
  problems: string[];
}

function isValid(a: Attempt): boolean {
  return a.draft !== null && a.problems.length === 0;
}

async function attempt(
  deps: AdjustWorkoutsDeps,
  prompt: string,
  current: readonly AdjustableWorkout[],
  ctx: AdjustContext,
): Promise<Attempt> {
  let raw: unknown;
  try {
    raw = await deps.generate(prompt, ADJUSTMENT_SCHEMA);
  } catch (error) {
    if (error instanceof AIInvalidJSONError) {
      return { draft: null, problems: ["Réponse non conforme au format JSON demandé."] };
    }
    throw error;
  }
  // Revalidation locale (ne fait pas confiance au fournisseur ni à un double de test).
  const schemaProblems = validate(raw, ADJUSTMENT_SCHEMA);
  if (schemaProblems.length > 0) return { draft: null, problems: schemaProblems.slice(0, 10) };
  const draft = normalizeAdjustment(raw as AdjustmentDraft);
  return { draft, problems: checkAdjustment(draft, current, ctx).problems };
}

function includes<T extends string>(list: readonly T[], value: unknown): value is T {
  return typeof value === "string" && (list as readonly string[]).includes(value);
}
