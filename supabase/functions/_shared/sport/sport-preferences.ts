// Revalidation côté serveur de `profiles.sport_preferences` (jsonb).
//
// La base ne contrôle que `jsonb_typeof = 'object'` : la fonction revalide elle-même le bloc avec
// les mêmes clés et les mêmes bornes que `SportPreferences.swift` (JafatanCore).
// Tout ou rien : `{}`, bloc absent, valeur d'énumération inconnue, type inattendu ou valeur hors
// bornes → `null` (« non rempli »). Aucune récupération partielle.

import { graphemeCount, normalizedFoods } from "../nutrition/food-preferences.ts";

export const SPORT_LEVELS = ["beginner", "intermediate", "advanced"] as const;
export type SportLevel = typeof SPORT_LEVELS[number];

/** Ordre d'affichage de `Equipment.allCases`. */
export const EQUIPMENT = [
  "full_gym",
  "dumbbells",
  "bodyweight",
  "resistance_bands",
  "kettlebell",
  "pull_up_bar",
  "bench",
] as const;
export type Equipment = typeof EQUIPMENT[number];

/** Du lundi au dimanche (`Weekday.allCases`). */
export const WEEKDAYS = [
  "monday",
  "tuesday",
  "wednesday",
  "thursday",
  "friday",
  "saturday",
  "sunday",
] as const;
export type Weekday = typeof WEEKDAYS[number];

export const SESSIONS_PER_WEEK_RANGE = { min: 1, max: 7 } as const;
export const SESSION_MINUTES_RANGE = { min: 10, max: 180 } as const;
export const MAX_DISLIKED_EXERCISE_LENGTH = 50;
export const MAX_DISLIKED_EXERCISES = 30;
export const MAX_FIXED_ACTIVITIES = 14;
export const MAX_FIXED_ACTIVITY_NAME_LENGTH = 50;
export const FIXED_ACTIVITY_MINUTES_RANGE = { min: 5, max: 600 } as const;
export const MAX_FIXED_MINUTES_PER_DAY = 1440;
export const MAX_INJURIES_LENGTH = 200;

export interface FixedActivity {
  readonly weekday: Weekday;
  /** Sans espaces autour, 1 à 50 caractères. */
  readonly name: string;
  readonly minutes: number;
}

export interface SportPreferences {
  readonly level: SportLevel;
  readonly sessionsPerWeek: number;
  readonly sessionMinutes: number;
  /** Au moins un, sans doublon, dans l'ordre de `EQUIPMENT`. */
  readonly equipment: readonly Equipment[];
  /** Sans doublon (casse et accents ignorés), sans entrée vide, dans l'ordre de saisie. */
  readonly dislikedExercises: readonly string[];
  readonly fixedActivities: readonly FixedActivity[];
  /** Douleurs ou blessures à ménager (texte libre, vide si aucune). */
  readonly injuries: string;
}

/** Préférences validées, ou `null` si le bloc est absent, vide ou illisible. */
export function parseSportPreferences(raw: unknown): SportPreferences | null {
  if (!isPlainObject(raw)) return null;
  if (Object.keys(raw).length === 0) return null;

  const level = raw.level;
  if (!isOneOf(level, SPORT_LEVELS)) return null;
  const sessionsPerWeek = raw.sessions_per_week;
  if (!isIntIn(sessionsPerWeek, SESSIONS_PER_WEEK_RANGE)) return null;
  const sessionMinutes = raw.session_minutes;
  if (!isIntIn(sessionMinutes, SESSION_MINUTES_RANGE)) return null;

  const rawEquipment = raw.equipment;
  if (!Array.isArray(rawEquipment) || !rawEquipment.every((e) => isOneOf(e, EQUIPMENT))) {
    return null;
  }
  const chosen = new Set(rawEquipment as Equipment[]);
  if (chosen.size === 0) return null;
  const equipment = EQUIPMENT.filter((e) => chosen.has(e));

  // Champs facultatifs (`decodeIfPresent` côté Swift : absent ou null → valeur par défaut).
  const rawDisliked = raw.disliked_exercises ?? [];
  if (!Array.isArray(rawDisliked) || !rawDisliked.every((e) => typeof e === "string")) {
    return null;
  }
  const dislikedExercises = normalizedFoods(rawDisliked as string[]);
  if (dislikedExercises.some((e) => graphemeCount(e) > MAX_DISLIKED_EXERCISE_LENGTH)) return null;
  if (dislikedExercises.length > MAX_DISLIKED_EXERCISES) return null;

  const rawFixed = raw.fixed_activities ?? [];
  if (!Array.isArray(rawFixed) || rawFixed.length > MAX_FIXED_ACTIVITIES) return null;
  const fixedActivities: FixedActivity[] = [];
  for (const item of rawFixed) {
    const activity = parseFixedActivity(item);
    if (!activity) return null;
    fixedActivities.push(activity);
  }
  const perDay = new Map<Weekday, number>();
  for (const a of fixedActivities) perDay.set(a.weekday, (perDay.get(a.weekday) ?? 0) + a.minutes);
  if ([...perDay.values()].some((m) => m > MAX_FIXED_MINUTES_PER_DAY)) return null;

  const rawInjuries = raw.injuries ?? "";
  if (typeof rawInjuries !== "string") return null;
  const injuries = rawInjuries.trim();
  if (graphemeCount(injuries) > MAX_INJURIES_LENGTH) return null;

  return {
    level,
    sessionsPerWeek,
    sessionMinutes,
    equipment,
    dislikedExercises,
    fixedActivities,
    injuries,
  };
}

function parseFixedActivity(raw: unknown): FixedActivity | null {
  if (!isPlainObject(raw)) return null;
  const { weekday, name, minutes } = raw;
  if (!isOneOf(weekday, WEEKDAYS)) return null;
  if (typeof name !== "string") return null;
  const trimmed = name.trim();
  if (trimmed === "" || graphemeCount(trimmed) > MAX_FIXED_ACTIVITY_NAME_LENGTH) return null;
  if (!isIntIn(minutes, FIXED_ACTIVITY_MINUTES_RANGE)) return null;
  return { weekday, name: trimmed, minutes };
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isOneOf<T extends string>(value: unknown, list: readonly T[]): value is T {
  return typeof value === "string" && (list as readonly string[]).includes(value);
}

function isIntIn(value: unknown, range: { min: number; max: number }): value is number {
  return typeof value === "number" && Number.isInteger(value) && value >= range.min &&
    value <= range.max;
}
