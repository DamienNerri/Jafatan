// Planification de la semaine et contrôle en code du programme proposé par l'IA (JAF-28).
//
// - `planWeek` : place les activités fixes à leur jour (jamais demandées à l'IA), garde au moins
//   un jour de repos et calcule le nombre de séances à générer (plafonné si besoin : le repos
//   prime, garde-fou santé).
// - `checkPlan` : vérifie la réponse de l'IA (nombre de séances, dates, durée, exercices
//   détestés, volume borné selon le niveau, bornes SQL). Les messages, en français, sont
//   renvoyés tels quels à l'IA dans la nouvelle demande.

import { foldText } from "../nutrition/food-preferences.ts";
import type { SportLevel, SportPreferences, Weekday } from "../sport/sport-preferences.ts";
import { WEEKDAYS } from "../sport/sport-preferences.ts";
import {
  durationRange,
  MAX_EXERCISES_PER_SESSION,
  MAX_SETS_PER_EXERCISE,
  MAX_SETS_PER_SESSION,
  MIN_EXERCISES_PER_SESSION,
  MIN_REST_DAYS,
  SQL_BOUNDS,
} from "./limits.ts";
import type { WorkoutPlanDraft } from "./schema.ts";

const DAY_MS = 86_400_000;

/** Les 7 dates (`yyyy-MM-dd`) de la semaine commençant à `weekStart` (un lundi). */
export function weekDates(weekStart: string): string[] {
  const t0 = Date.parse(`${weekStart}T00:00:00Z`);
  return Array.from({ length: 7 }, (_, i) => new Date(t0 + i * DAY_MS).toISOString().slice(0, 10));
}

/** Date du jour `weekday` dans la semaine commençant à `weekStart`. */
export function dateOf(weekStart: string, weekday: Weekday): string {
  return weekDates(weekStart)[WEEKDAYS.indexOf(weekday)];
}

/** Vrai si `date` (`yyyy-MM-dd` valide) est un lundi. */
export function isMonday(date: string): boolean {
  return new Date(`${date}T00:00:00Z`).getUTCDay() === 1;
}

/** Activité fixe placée en code à sa date. */
export interface FixedWorkout {
  readonly date: string;
  readonly name: string;
  readonly minutes: number;
}

export interface WeekPlan {
  readonly fixed: readonly FixedWorkout[];
  /** Jours sans activité fixe, où l'IA peut placer une séance. */
  readonly freeDates: readonly string[];
  /** Nombre exact de séances que l'IA doit générer. */
  readonly sessionsToGenerate: number;
  /** Vrai si le nombre de séances demandé a été réduit pour garder un jour de repos. */
  readonly capped: boolean;
}

/** Semaine planifiée, ou `null` si les activités fixes occupent tous les jours (aucun repos). */
export function planWeek(prefs: SportPreferences, weekStart: string): WeekPlan | null {
  const fixed = prefs.fixedActivities.map((a) => ({
    date: dateOf(weekStart, a.weekday),
    name: a.name,
    minutes: a.minutes,
  }));
  const taken = new Set(fixed.map((f) => f.date));
  const freeDates = weekDates(weekStart).filter((d) => !taken.has(d));
  if (freeDates.length < MIN_REST_DAYS) return null;
  const maxSessions = freeDates.length - MIN_REST_DAYS;
  const sessionsToGenerate = Math.min(prefs.sessionsPerWeek, maxSessions);
  return {
    fixed,
    freeDates,
    sessionsToGenerate,
    capped: sessionsToGenerate < prefs.sessionsPerWeek,
  };
}

export interface WorkoutPlanContext {
  readonly weekStart: string;
  readonly level: SportLevel;
  readonly sessionMinutes: number;
  readonly week: WeekPlan;
  readonly dislikedExercises: readonly string[];
}

export interface CheckResult {
  readonly problems: string[];
}

/** Contrôle complet du programme proposé ; `problems` vide = programme accepté. */
export function checkPlan(draft: WorkoutPlanDraft, ctx: WorkoutPlanContext): CheckResult {
  const problems: string[] = [];
  const week = new Set(weekDates(ctx.weekStart));
  const free = new Set(ctx.week.freeDates);
  const fixedDates = new Set(ctx.week.fixed.map((f) => f.date));
  const duration = durationRange(ctx.sessionMinutes);
  const maxSets = MAX_SETS_PER_SESSION[ctx.level];
  const disliked = ctx.dislikedExercises.map(foldText).filter((d) => d !== "");

  if (draft.workouts.length !== ctx.week.sessionsToGenerate) {
    problems.push(
      `Il faut exactement ${ctx.week.sessionsToGenerate} séance(s), reçu ${draft.workouts.length}.`,
    );
  }

  const seen = new Set<string>();
  draft.workouts.forEach((w, i) => {
    const label = `Séance ${i + 1} (${w.date})`;
    if (!week.has(w.date)) {
      problems.push(`${label} : date hors de la semaine.`);
    } else if (fixedDates.has(w.date)) {
      problems.push(`${label} : ce jour est réservé à une activité fixe.`);
    } else if (!free.has(w.date)) {
      problems.push(`${label} : jour non disponible.`);
    }
    if (seen.has(w.date)) problems.push(`${label} : une seule séance par jour.`);
    seen.add(w.date);

    if (
      !Number.isInteger(w.duration_minutes) || w.duration_minutes < duration.min ||
      w.duration_minutes > duration.max
    ) {
      problems.push(
        `${label} : durée ${w.duration_minutes} min, attendu entre ${duration.min} et ${duration.max} min.`,
      );
    }

    const n = w.exercises.length;
    if (n < MIN_EXERCISES_PER_SESSION || n > MAX_EXERCISES_PER_SESSION) {
      problems.push(
        `${label} : ${n} exercice(s), attendu de ${MIN_EXERCISES_PER_SESSION} à ${MAX_EXERCISES_PER_SESSION}.`,
      );
    }

    let totalSets = 0;
    w.exercises.forEach((e, j) => {
      const ex = `${label}, exercice ${j + 1} (${e.name})`;
      // Points de code, comme `char_length` en SQL.
      const nameLength = [...e.name].length;
      if (
        nameLength < SQL_BOUNDS.exerciseNameLength.min ||
        nameLength > SQL_BOUNDS.exerciseNameLength.max
      ) {
        problems.push(`${ex} : nom vide ou trop long (80 caractères au plus).`);
      }
      const folded = foldText(e.name);
      if (disliked.some((d) => isDislikedMatch(folded, d))) {
        problems.push(`${ex} : exercice détesté par l'utilisateur, à remplacer.`);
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
      totalSets += Number.isFinite(e.sets) ? e.sets : 0;
    });
    if (totalSets > maxSets) {
      problems.push(
        `${label} : ${totalSets} séries au total, ${maxSets} au plus pour ce niveau.`,
      );
    }
  });

  // Au moins un jour sans aucune séance (activités fixes comprises).
  const busy = new Set([...fixedDates, ...draft.workouts.map((w) => w.date)]);
  const restDays = [...week].filter((d) => !busy.has(d)).length;
  if (restDays < MIN_REST_DAYS) {
    problems.push(`Il faut au moins ${MIN_REST_DAYS} jour de repos sans aucune séance.`);
  }

  return { problems };
}

/** Nom de moins de 3 caractères : en dessous, seul le mot entier compte (« abs », pas « a »). */
export const MIN_SUBSTRING_MATCH_LENGTH = 3;

/**
 * Vrai si l'exercice `name` (déjà replié par `foldText`) correspond à l'exercice détesté `disliked`
 * (replié aussi) : le nom le contient (« burpees avec pompe » pour « burpee ») ; pour un nom très
 * court, mot entier seulement, pour ne pas tout refuser.
 */
export function isDislikedMatch(name: string, disliked: string): boolean {
  if (disliked.length >= MIN_SUBSTRING_MATCH_LENGTH) return name.includes(disliked);
  return name.split(/[^\p{L}\p{N}]+/u).includes(disliked);
}

function isIntIn(value: number, min: number, max: number): boolean {
  return Number.isInteger(value) && value >= min && value <= max;
}
