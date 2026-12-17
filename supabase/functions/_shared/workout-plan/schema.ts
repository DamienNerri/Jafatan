// Format JSON d'un programme sportif produit par l'IA (JAF-28).
//
// L'IA ne produit QUE les séances générées : les activités fixes sont placées en code à leur jour
// (`kind = fixed_activity`), jamais demandées à l'IA. Les bornes (durée, volume, dates…) sont
// contrôlées en code par `check.ts` avec les constantes de `limits.ts`.

import type { JSONSchema } from "../ai/types.ts";

/** Types de séance que l'IA peut proposer (`fixed_activity` est réservé au code). */
export const GENERATED_KINDS = ["strength", "cardio", "mobility"] as const;
export type GeneratedKind = typeof GENERATED_KINDS[number];

export interface DraftExercise {
  name: string;
  sets: number;
  reps: number;
  rest_seconds: number;
  /** Charge indicative en kg (absente pour le poids du corps). */
  load_kg?: number;
}

export interface DraftWorkout {
  date: string;
  kind: GeneratedKind;
  duration_minutes: number;
  exercises: DraftExercise[];
}

export interface WorkoutPlanDraft {
  workouts: DraftWorkout[];
}

export const WORKOUT_PLAN_SCHEMA: JSONSchema = {
  type: "object",
  required: ["workouts"],
  properties: {
    workouts: {
      type: "array",
      items: {
        type: "object",
        required: ["date", "kind", "duration_minutes", "exercises"],
        properties: {
          date: { type: "string" },
          kind: { type: "string", enum: GENERATED_KINDS },
          duration_minutes: { type: "integer" },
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

/**
 * Copie normalisée : textes sans espaces autour, charge arrondie à 0,1 kg comme la colonne
 * `numeric(5,1)` (la valeur contrôlée = la valeur enregistrée).
 */
export function normalizeDraft(draft: WorkoutPlanDraft): WorkoutPlanDraft {
  return {
    workouts: draft.workouts.map((w) => ({
      date: w.date.trim(),
      kind: w.kind,
      duration_minutes: w.duration_minutes,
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
