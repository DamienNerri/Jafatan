// Ajustement des séances restantes de la semaine après un ressenti (JAF-32).
//
// Tout ce qui borne l'ajustement est décidé ICI, en code, jamais par l'IA :
// - `decideDirection` : douleur > séance dure (baisse) > séance facile (hausse) > rien ; une seule
//   hausse par programme, donc +10 % au plus par semaine ;
// - `checkAdjustment` : contrôle la proposition de l'IA (mêmes séances, exercices douloureux et
//   détestés absents, +10 % au plus par exercice en hausse et sur la charge OU le volume, jamais
//   les deux, volume de chaque séance ≤ 90 % en baisse, aucune hausse sinon, repos jamais réduit,
//   remplacement en douleur jamais plus intense que l'exercice retiré, bornes de `checkPlan`) ;
// - `fallbackAdjustment` : ajustement prudent fait par le code seul (IA indisponible ou refusée).
// Les messages, en français, sont renvoyés tels quels à l'IA dans la nouvelle demande.

import type { JSONSchema } from "../ai/types.ts";
import { foldText } from "../nutrition/food-preferences.ts";
import type { SportLevel } from "../sport/sport-preferences.ts";
import { isDislikedMatch } from "./check.ts";
import {
  DELOAD_PERCENT,
  EASY_MAX_DIFFICULTY,
  HARD_DIFFICULTY,
  HARD_MISSED_REPS_PERCENT,
  HIGH_FATIGUE,
  MAX_EXERCISES_PER_SESSION,
  MAX_SETS_PER_EXERCISE,
  MAX_SETS_PER_SESSION,
  MAX_WEEKLY_PROGRESSION_PERCENT,
  MIN_EXERCISES_PER_SESSION,
  SQL_BOUNDS,
} from "./limits.ts";
import type { DraftExercise } from "./schema.ts";

export type AdjustDirection = "up" | "down" | "pain" | "none";

/** Conseil de prudence, toujours présent dans le message de douleur (fixé en code). */
export const PAIN_HEALTH_ADVICE = "Si elle persiste, parles-en à un professionnel de santé.";

/**
 * Message de prudence renvoyé à l'app dès qu'une douleur est signalée (fixé en code). Il ne
 * décrit que ce qui a vraiment été fait : exercices douloureux retirés, séances adaptées, ou rien.
 */
export function painHealthMessage(removedPainful: number, adjustedCount: number): string {
  if (removedPainful > 0) {
    return `Douleur signalée : on a retiré les exercices concernés de tes prochaines séances. ${PAIN_HEALTH_ADVICE}`;
  }
  if (adjustedCount > 0) {
    return `Douleur signalée : on a adapté tes prochaines séances. ${PAIN_HEALTH_ADVICE}`;
  }
  return `Douleur signalée : ménage-toi et écoute ton corps. ${PAIN_HEALTH_ADVICE}`;
}

/** Nombre d'exercices signalés douloureux présents avant l'ajustement et absents après. */
export function removedPainfulCount(
  current: readonly AdjustableWorkout[],
  applied: AdjustmentDraft | null,
  painfulExercises: readonly string[],
): number {
  const painful = painfulExercises.map(foldText).filter((d) => d !== "");
  if (!applied || painful.length === 0) return 0;
  const after = new Map(
    applied.workouts.map((w) => [w.workout_id, new Set(w.exercises.map((e) => foldText(e.name)))]),
  );
  let count = 0;
  for (const w of current) {
    const kept = after.get(w.workout_id);
    for (const e of w.exercises) {
      const folded = foldText(e.name);
      if (painful.some((d) => isDislikedMatch(folded, d)) && !kept?.has(folded)) count++;
    }
  }
  return count;
}

/** Ressenti lu en base, SANS le commentaire libre (jamais lu par la fonction). */
export interface FeedbackRecord {
  difficulty: number;
  fatigue: number;
  enjoyment: number;
  pain: boolean;
  pain_area: string | null;
  pain_exercise_ids: number[];
}

export interface ExerciseRecord {
  id: number;
  position: number;
  exercise_name: string;
  sets: number;
  reps: number;
  planned_load_kg: number | null;
  rest_seconds: number;
}

export interface WorkoutRecord {
  id: number;
  scheduled_on: string;
  kind: string;
  is_fixed_activity: boolean;
  duration_minutes: number;
  status: string;
  exercises: ExerciseRecord[];
  /** Vrai si au moins une série a été faite (séance commencée). */
  has_done_sets: boolean;
}

export interface DoneSetRecord {
  workout_exercise_id: number;
  set_number: number;
  reps_done: number;
  load_kg: number | null;
}

/** Séance ajustable avec ses exercices au format de l'IA. */
export interface AdjustableWorkout {
  workout_id: number;
  exercises: DraftExercise[];
}

export interface AdjustmentDraft {
  workouts: AdjustableWorkout[];
}

export interface AdjustContext {
  readonly direction: Exclude<AdjustDirection, "none">;
  readonly level: SportLevel;
  readonly dislikedExercises: readonly string[];
  /** Noms des exercices signalés douloureux (vide sans douleur). */
  readonly painfulExercises: readonly string[];
}

// --- Direction ----------------------------------------------------------------------------

/**
 * Part (en %) des répétitions prévues non faites : une série absente compte pour 0 répétition,
 * une série faite au-delà du prévu ne compense pas une autre. `null` si rien n'était prévu.
 */
export function missedRepsPercent(
  exercises: readonly ExerciseRecord[],
  sets: readonly DoneSetRecord[],
): number | null {
  let planned = 0;
  let missed = 0;
  for (const e of exercises) {
    for (let n = 1; n <= e.sets; n++) {
      const done = sets.find((s) => s.workout_exercise_id === e.id && s.set_number === n);
      planned += e.reps;
      missed += Math.max(0, e.reps - (done?.reps_done ?? 0));
    }
  }
  if (planned === 0) return null;
  return (missed * 100) / planned;
}

/**
 * Direction de l'ajustement : douleur > séance dure (baisse) > séance facile (hausse) > rien.
 * Hausse refusée si le programme en a déjà reçu une (+10 % au plus par semaine).
 */
export function decideDirection(
  feedback: FeedbackRecord,
  exercises: readonly ExerciseRecord[],
  sets: readonly DoneSetRecord[],
  planAlreadyIncreased: boolean,
): AdjustDirection {
  if (feedback.pain) return "pain";
  const missed = missedRepsPercent(exercises, sets);
  if (
    feedback.difficulty >= HARD_DIFFICULTY || feedback.fatigue >= HIGH_FATIGUE ||
    (missed !== null && missed >= HARD_MISSED_REPS_PERCENT)
  ) {
    return "down";
  }
  if (feedback.difficulty <= EASY_MAX_DIFFICULTY && missed === 0 && !planAlreadyIncreased) {
    return "up";
  }
  return "none";
}

/**
 * Séances encore ajustables : prévues, ni activité fixe ni commencées, avec au moins un exercice,
 * datées après la séance source. Triées par date.
 * Pas de filtre par semaine : un programme couvre une seule semaine (`week_start`), donc ses
 * séances sont toutes dans la semaine. À revoir si un programme couvre un jour plusieurs semaines.
 */
export function remainingWorkouts(
  source: WorkoutRecord,
  planWorkouts: readonly WorkoutRecord[],
): WorkoutRecord[] {
  return planWorkouts
    .filter((w) =>
      w.id !== source.id && w.status === "planned" && !w.is_fixed_activity &&
      w.kind !== "fixed_activity" && !w.has_done_sets && w.exercises.length > 0 &&
      w.scheduled_on > source.scheduled_on
    )
    .sort((a, b) => a.scheduled_on.localeCompare(b.scheduled_on) || a.id - b.id);
}

/** Exercices d'une séance au format de l'IA, dans l'ordre. */
export function toAdjustable(w: WorkoutRecord): AdjustableWorkout {
  return {
    workout_id: w.id,
    exercises: [...w.exercises]
      .sort((a, b) => a.position - b.position)
      .map((e) => {
        const base = {
          name: e.exercise_name,
          sets: e.sets,
          reps: e.reps,
          rest_seconds: e.rest_seconds,
        };
        return e.planned_load_kg === null || e.planned_load_kg === undefined
          ? base
          : { ...base, load_kg: Number(e.planned_load_kg) };
      }),
  };
}

// --- Limites --------------------------------------------------------------------------------

/** Volume d'un exercice : séries × répétitions. */
export function volume(e: DraftExercise): number {
  return e.sets * e.reps;
}

/** Volume au plus après une hausse : +10 %, arrondi vers le bas (30 → 33). */
export function maxIncreasedVolume(current: number): number {
  return Math.floor((current * (100 + MAX_WEEKLY_PROGRESSION_PERCENT)) / 100);
}

/** Charge au plus après une hausse : +10 %, arrondie vers le bas à 0,1 kg (16 → 17,6). */
export function maxIncreasedLoad(current: number): number {
  return Math.floor((Math.round(current * 10) * (100 + MAX_WEEKLY_PROGRESSION_PERCENT)) / 100) /
    10;
}

/** Retire une série à chaque exercice (au moins une). */
function minusOneSet(exercises: readonly DraftExercise[]): DraftExercise[] {
  return exercises.map((e) => ({ ...e, sets: Math.max(1, e.sets - 1) }));
}

/**
 * Volume total au plus d'une séance après une baisse : 90 % du volume actuel (arrondi vers le
 * bas), sauf si retirer une série à chaque exercice ne suffit pas à l'atteindre (exercices déjà à
 * une série, ex. cardio 1 × 1) : le volume du repli est alors accepté.
 */
export function maxDeloadedVolume(exercises: readonly DraftExercise[]): number {
  const total = exercises.reduce((sum, e) => sum + volume(e), 0);
  const deloaded = Math.floor((total * (100 - DELOAD_PERCENT)) / 100);
  const fallback = minusOneSet(exercises).reduce((sum, e) => sum + volume(e), 0);
  return Math.max(deloaded, fallback);
}

// --- Contrôle -------------------------------------------------------------------------------

export interface CheckResult {
  readonly problems: string[];
}

/** Contrôle complet de la proposition ; `problems` vide = ajustement accepté. */
export function checkAdjustment(
  draft: AdjustmentDraft,
  current: readonly AdjustableWorkout[],
  ctx: AdjustContext,
): CheckResult {
  const problems: string[] = [];
  const byId = new Map(current.map((w) => [w.workout_id, w]));
  const disliked = ctx.dislikedExercises.map(foldText).filter((d) => d !== "");
  const painful = ctx.painfulExercises.map(foldText).filter((d) => d !== "");
  const maxSets = MAX_SETS_PER_SESSION[ctx.level];
  const minExercises = ctx.direction === "pain" ? 0 : MIN_EXERCISES_PER_SESSION;

  const seen = new Set<number>();
  for (const w of draft.workouts) {
    const label = `Séance ${w.workout_id}`;
    const before = byId.get(w.workout_id);
    if (!before) {
      problems.push(`${label} : séance inconnue ou non modifiable.`);
      continue;
    }
    if (seen.has(w.workout_id)) {
      problems.push(`${label} : une seule entrée par séance.`);
      continue;
    }
    seen.add(w.workout_id);

    const n = w.exercises.length;
    if (n < minExercises || n > MAX_EXERCISES_PER_SESSION) {
      problems.push(
        `${label} : ${n} exercice(s), attendu de ${minExercises} à ${MAX_EXERCISES_PER_SESSION}.`,
      );
    }

    const previous = new Map<string, DraftExercise>();
    for (const e of before.exercises) {
      const key = foldText(e.name);
      if (!previous.has(key)) previous.set(key, e);
    }
    const keptKeys = new Set<string>();
    const addedExercises: { e: DraftExercise; ex: string }[] = [];
    let totalSets = 0;

    w.exercises.forEach((e, j) => {
      const ex = `${label}, exercice ${j + 1} (${e.name})`;
      problems.push(...boundsProblems(e, ex));
      totalSets += Number.isFinite(e.sets) ? e.sets : 0;
      const folded = foldText(e.name);
      if (disliked.some((d) => isDislikedMatch(folded, d))) {
        problems.push(`${ex} : exercice détesté par l'utilisateur, à remplacer.`);
      }
      if (painful.some((d) => isDislikedMatch(folded, d))) {
        problems.push(`${ex} : exercice signalé douloureux, à retirer.`);
      }

      const old = previous.get(folded);
      if (!old) {
        addedExercises.push({ e, ex });
        if (ctx.direction !== "pain") {
          problems.push(`${ex} : nouvel exercice interdit, garde les exercices prévus.`);
        }
        return;
      }
      keptKeys.add(folded);
      problems.push(...keptProblems(e, old, ctx.direction, ex));
    });

    if (totalSets > maxSets) {
      problems.push(`${label} : ${totalSets} séries au total, ${maxSets} au plus pour ce niveau.`);
    }
    const removedExercises = [...previous.entries()]
      .filter(([k]) => !keptKeys.has(k))
      .map(([, e]) => e);
    const removed = removedExercises.length;
    const added = addedExercises.length;
    if (ctx.direction === "up" && removed > 0) {
      problems.push(`${label} : garde tous les exercices prévus.`);
    }
    if (ctx.direction === "pain") {
      if (added > removed) {
        problems.push(
          `${label} : ${added} exercice(s) ajouté(s) pour ${removed} retiré(s), au plus un remplacement par exercice retiré.`,
        );
      } else {
        problems.push(...replacementProblems(addedExercises, removedExercises));
      }
      const beforeSets = before.exercises.reduce((sum, e) => sum + e.sets, 0);
      if (totalSets > beforeSets) {
        problems.push(
          `${label} : ${totalSets} séries au total, ${beforeSets} au plus (aucune hausse).`,
        );
      }
    }
    if (ctx.direction === "down") {
      const total = w.exercises.reduce(
        (sum, e) => sum + (Number.isFinite(e.sets) ? volume(e) : 0),
        0,
      );
      const limit = maxDeloadedVolume(before.exercises);
      if (total > limit) {
        problems.push(
          `${label} : volume de ${total} répétitions, ${limit} au plus (baisse d'au moins ${DELOAD_PERCENT} %).`,
        );
      }
    }
  }

  for (const w of current) {
    if (!seen.has(w.workout_id)) problems.push(`Séance ${w.workout_id} : manquante.`);
  }
  return { problems };
}

/** Bornes de `checkPlan` et des colonnes SQL. */
function boundsProblems(e: DraftExercise, ex: string): string[] {
  const problems: string[] = [];
  const nameLength = [...e.name].length;
  if (
    nameLength < SQL_BOUNDS.exerciseNameLength.min || nameLength > SQL_BOUNDS.exerciseNameLength.max
  ) {
    problems.push(`${ex} : nom vide ou trop long (80 caractères au plus).`);
  }
  if (!isIntIn(e.sets, 1, Math.min(MAX_SETS_PER_EXERCISE, SQL_BOUNDS.sets.max))) {
    problems.push(`${ex} : ${e.sets} séries, attendu de 1 à ${MAX_SETS_PER_EXERCISE}.`);
  }
  if (!isIntIn(e.reps, SQL_BOUNDS.reps.min, SQL_BOUNDS.reps.max)) {
    problems.push(`${ex} : ${e.reps} répétitions, attendu de 1 à 100.`);
  }
  if (!isIntIn(e.rest_seconds, SQL_BOUNDS.restSeconds.min, SQL_BOUNDS.restSeconds.max)) {
    problems.push(`${ex} : repos de ${e.rest_seconds} s, attendu de 0 à 600 s.`);
  }
  if (
    e.load_kg !== undefined &&
    !(Number.isFinite(e.load_kg) && e.load_kg >= SQL_BOUNDS.loadKg.min &&
      e.load_kg <= SQL_BOUNDS.loadKg.max)
  ) {
    problems.push(`${ex} : charge de ${e.load_kg} kg, attendu de 0 à 500 kg.`);
  }
  return problems;
}

/**
 * Remplacement doux d'un exercice retiré (douleur) : jamais plus intense que lui, c'est-à-dire
 * au plus autant de séries et de séries × répétitions, pas plus de charge (aucune si l'exercice
 * retiré était au poids du corps) et au moins autant de repos. Chaque exercice retiré ne
 * justifie qu'un remplacement (appariement).
 */
export function isGentlerThan(e: DraftExercise, removed: DraftExercise): boolean {
  if (!Number.isFinite(e.sets) || !Number.isFinite(e.reps)) return false;
  if (e.sets > removed.sets || volume(e) > volume(removed)) return false;
  if (!(e.rest_seconds >= removed.rest_seconds)) return false;
  const load = e.load_kg ?? 0;
  const removedLoad = removed.load_kg ?? 0;
  return Number.isFinite(load) && load <= removedLoad;
}

function replacementProblems(
  added: readonly { e: DraftExercise; ex: string }[],
  removed: readonly DraftExercise[],
): string[] {
  // Appariement (chemins augmentants) : chaque ajout doit trouver son exercice retiré.
  const owner: (number | undefined)[] = removed.map(() => undefined);
  const tryMatch = (i: number, visited: Set<number>): boolean => {
    for (let r = 0; r < removed.length; r++) {
      if (visited.has(r) || !isGentlerThan(added[i].e, removed[r])) continue;
      visited.add(r);
      const current = owner[r];
      if (current === undefined || tryMatch(current, visited)) {
        owner[r] = i;
        return true;
      }
    }
    return false;
  };
  const problems: string[] = [];
  added.forEach(({ ex }, i) => {
    if (!tryMatch(i, new Set())) {
      problems.push(
        `${ex} : remplacement plus intense que l'exercice retiré (au plus autant de séries, de séries × répétitions et de charge, au moins autant de repos).`,
      );
    }
  });
  return problems;
}

/**
 * Exercice conservé : en hausse, +10 % au plus sur la charge OU le volume (jamais les deux) ;
 * aucune hausse sinon ; repos jamais réduit.
 */
function keptProblems(
  e: DraftExercise,
  old: DraftExercise,
  direction: AdjustContext["direction"],
  ex: string,
): string[] {
  const problems: string[] = [];
  const up = direction === "up";
  if (Number.isFinite(e.rest_seconds) && e.rest_seconds < old.rest_seconds) {
    problems.push(
      `${ex} : repos de ${e.rest_seconds} s, ${old.rest_seconds} s au moins (ne réduis jamais le repos).`,
    );
  }
  const loadUp = old.load_kg !== undefined && e.load_kg !== undefined && e.load_kg > old.load_kg;
  const volumeUp = Number.isFinite(e.sets) && Number.isFinite(e.reps) && volume(e) > volume(old);
  if (loadUp && volumeUp) {
    problems.push(
      `${ex} : charge et volume en hausse, augmente la charge OU les séries × répétitions, pas les deux.`,
    );
  }
  if (old.load_kg === undefined) {
    if (e.load_kg !== undefined && e.load_kg > 0) {
      problems.push(`${ex} : exercice au poids du corps, n'ajoute pas de charge.`);
    }
  } else if (e.load_kg !== undefined) {
    const limit = up ? maxIncreasedLoad(old.load_kg) : old.load_kg;
    if (e.load_kg > limit) {
      problems.push(`${ex} : charge de ${e.load_kg} kg, ${limit} kg au plus.`);
    }
  }
  if (Number.isFinite(e.sets) && Number.isFinite(e.reps)) {
    const limit = up ? maxIncreasedVolume(volume(old)) : volume(old);
    if (volume(e) > limit) {
      problems.push(
        `${ex} : ${e.sets} × ${e.reps}, ${limit} répétitions au plus (séries × répétitions).`,
      );
    }
  }
  return problems;
}

// --- Repli en code --------------------------------------------------------------------------

/**
 * Ajustement prudent fait par le code seul : douleur → exercices douloureux retirés et une série
 * de moins aux autres ; baisse → une série de moins par exercice (au moins une) ; hausse → rien
 * (`null`, jamais de hausse sans proposition contrôlée).
 */
export function fallbackAdjustment(
  current: readonly AdjustableWorkout[],
  ctx: AdjustContext,
): AdjustmentDraft | null {
  if (ctx.direction === "up") return null;
  const painful = ctx.painfulExercises.map(foldText).filter((d) => d !== "");
  return {
    workouts: current.map((w) => ({
      workout_id: w.workout_id,
      exercises: minusOneSet(
        w.exercises.filter((e) => !painful.some((d) => isDislikedMatch(foldText(e.name), d))),
      ),
    })),
  };
}

/** Séances dont les exercices changent vraiment (les autres ne sont pas réécrites). */
export function changedWorkouts(
  draft: AdjustmentDraft,
  current: readonly AdjustableWorkout[],
): AdjustableWorkout[] {
  const byId = new Map(current.map((w) => [w.workout_id, w]));
  return draft.workouts.filter((w) => {
    const before = byId.get(w.workout_id);
    return !before || JSON.stringify(canonical(before)) !== JSON.stringify(canonical(w));
  });
}

function canonical(w: AdjustableWorkout) {
  return w.exercises.map((e) => [e.name, e.sets, e.reps, e.rest_seconds, e.load_kg ?? null]);
}

// --- Format de l'IA -------------------------------------------------------------------------

export const ADJUSTMENT_SCHEMA: JSONSchema = {
  type: "object",
  required: ["workouts"],
  properties: {
    workouts: {
      type: "array",
      items: {
        type: "object",
        required: ["workout_id", "exercises"],
        properties: {
          workout_id: { type: "integer" },
          exercises: {
            type: "array",
            items: {
              type: "object",
              required: ["name", "sets", "reps", "rest_seconds"],
              properties: {
                name: { type: "string" },
                sets: { type: "integer" },
                reps: { type: "integer" },
                rest_seconds: { type: "integer" },
                load_kg: { type: "number" },
              },
            },
          },
        },
      },
    },
  },
};

/** Copie normalisée (comme `normalizeDraft`) : noms sans espaces superflus, charge à 0,1 kg. */
export function normalizeAdjustment(draft: AdjustmentDraft): AdjustmentDraft {
  return {
    workouts: draft.workouts.map((w) => ({
      workout_id: w.workout_id,
      exercises: w.exercises.map((e) => {
        const base = {
          name: e.name.trim().replace(/\s+/g, " "),
          sets: e.sets,
          reps: e.reps,
          rest_seconds: e.rest_seconds,
        };
        return e.load_kg === undefined || e.load_kg === null
          ? base
          : { ...base, load_kg: Math.round(e.load_kg * 10) / 10 };
      }),
    })),
  };
}

function isIntIn(value: number, min: number, max: number): boolean {
  return Number.isInteger(value) && value >= min && value <= max;
}
