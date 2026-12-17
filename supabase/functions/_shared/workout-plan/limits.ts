// Garde-fous du programme sportif (JAF-28), fixés en code et testés, jamais fournis par l'IA.
//
// Garde-fou santé : ne jamais relever ces plafonds (ni réduire le repos) sans ticket validé par
// Damien. Les bornes SQL reprennent les contraintes des tables de JAF-11 (dernière barrière).

import type { SportLevel } from "../sport/sport-preferences.ts";

/** Séries au plus par séance générée, selon le niveau (progression prudente). */
export const MAX_SETS_PER_SESSION: Readonly<Record<SportLevel, number>> = {
  beginner: 12,
  intermediate: 18,
  advanced: 24,
};

/** Séries au plus par exercice. */
export const MAX_SETS_PER_EXERCISE = 5;

/** Exercices au plus par séance générée (au moins un). */
export const MAX_EXERCISES_PER_SESSION = 8;
export const MIN_EXERCISES_PER_SESSION = 1;

/** Au moins un jour sans aucune séance dans la semaine (fiche Agent Programme sportif). */
export const MIN_REST_DAYS = 1;

/** Tolérance (en %) sur la durée d'une séance générée par rapport à la durée choisie. */
export const DURATION_TOLERANCE_PERCENT = 10;

/** Bornes des colonnes de `workout_exercises` (migration JAF-11). */
export const SQL_BOUNDS = {
  sets: { min: 1, max: 20 },
  reps: { min: 1, max: 100 },
  restSeconds: { min: 0, max: 600 },
  loadKg: { min: 0, max: 500 },
  exerciseNameLength: { min: 1, max: 80 },
  durationMinutes: { min: 5, max: 600 },
} as const;

/** Durées acceptées pour une séance générée : durée choisie ± 10 %, arrondie vers l'intérieur. */
export function durationRange(sessionMinutes: number): { min: number; max: number } {
  return {
    // Calcul en entiers puis une seule division : pas d'erreur d'arrondi flottant (45 → 41-49).
    min: Math.max(
      SQL_BOUNDS.durationMinutes.min,
      Math.ceil((sessionMinutes * (100 - DURATION_TOLERANCE_PERCENT)) / 100),
    ),
    max: Math.min(
      SQL_BOUNDS.durationMinutes.max,
      Math.floor((sessionMinutes * (100 + DURATION_TOLERANCE_PERCENT)) / 100),
    ),
  };
}
