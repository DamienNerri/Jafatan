// Fonction serveur `adjust-workouts` : ajuste les séances restantes de la semaine de l'appelant
// d'après le ressenti d'une séance terminée (JAF-32).
//
// Aucune clé service role ici : toutes les lectures et l'écriture passent par le client Supabase
// créé avec le JETON DE L'APPELANT (RLS appliquée). SUPABASE_URL et SUPABASE_ANON_KEY sont
// fournies d'office par Supabase aux fonctions ; MISTRAL_API_KEY (et GEMINI_API_KEY, facultative)
// sont des secrets Supabase, jamais dans le dépôt. L'IA n'est appelée que via `generateJSON`.
// Le commentaire libre du ressenti n'est jamais lu (colonne absente du select).
import { createClient } from "npm:@supabase/supabase-js@2";
import { generateJSON } from "../_shared/ai/index.ts";
import type {
  DoneSetRecord,
  ExerciseRecord,
  FeedbackRecord,
  WorkoutRecord,
} from "../_shared/workout-plan/adjust.ts";
import { AdjustmentExistsError, handleAdjustWorkouts, SportProfileRecord } from "./handler.ts";

const url = Deno.env.get("SUPABASE_URL") ?? "";
const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";

function clientFor(jwt: string) {
  return createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${jwt}` } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
}

const WORKOUT_COLUMNS = "id,plan_id,scheduled_on,kind,is_fixed_activity,duration_minutes,status," +
  "workout_exercises(id,position,exercise_name,sets,reps,planned_load_kg,rest_seconds)";

interface WorkoutRow extends Omit<WorkoutRecord, "exercises" | "has_done_sets"> {
  plan_id: number;
  workout_exercises: ExerciseRecord[] | null;
}

Deno.serve((req) =>
  handleAdjustWorkouts(req, {
    async getUserId(jwt) {
      const { data, error } = await clientFor(jwt).auth.getUser(jwt);
      if (error || !data.user) return null;
      return data.user.id;
    },
    async loadProfile(jwt, userId) {
      const { data, error } = await clientFor(jwt)
        .from("profiles")
        .select("goal,pace,sport_preferences")
        .eq("id", userId)
        .maybeSingle();
      if (error) throw error;
      return (data as SportProfileRecord | null) ?? null;
    },
    async loadSource(jwt, workoutId) {
      const db = clientFor(jwt);
      // RLS : une séance d'un autre utilisateur est invisible.
      const { data: sourceRow, error: sourceError } = await db
        .from("workouts")
        .select("plan_id")
        .eq("id", workoutId)
        .maybeSingle();
      if (sourceError) throw sourceError;
      if (!sourceRow) return null;
      const planId = Number((sourceRow as { plan_id: number }).plan_id);

      const { data: rows, error: workoutsError } = await db
        .from("workouts")
        .select(WORKOUT_COLUMNS)
        .eq("plan_id", planId);
      if (workoutsError) throw workoutsError;
      const workoutRows = (rows ?? []) as unknown as WorkoutRow[];
      const exerciseIds = workoutRows.flatMap((w) => (w.workout_exercises ?? []).map((e) => e.id));

      let sets: DoneSetRecord[] = [];
      if (exerciseIds.length > 0) {
        const { data, error } = await db
          .from("workout_sets_done")
          .select("workout_exercise_id,set_number,reps_done,load_kg")
          .in("workout_exercise_id", exerciseIds);
        if (error) throw error;
        sets = (data ?? []) as DoneSetRecord[];
      }
      const exercisesWithSets = new Set(sets.map((s) => s.workout_exercise_id));

      const planWorkouts: WorkoutRecord[] = workoutRows.map((w) => {
        const exercises = (w.workout_exercises ?? []).map((e) => ({
          ...e,
          planned_load_kg: e.planned_load_kg === null ? null : Number(e.planned_load_kg),
        }));
        return {
          id: w.id,
          scheduled_on: w.scheduled_on,
          kind: w.kind,
          is_fixed_activity: w.is_fixed_activity,
          duration_minutes: w.duration_minutes,
          status: w.status,
          exercises,
          has_done_sets: exercises.some((e) => exercisesWithSets.has(e.id)),
        };
      });
      const workout = planWorkouts.find((w) => w.id === workoutId);
      if (!workout) return null;
      const sourceExerciseIds = new Set(workout.exercises.map((e) => e.id));

      // Sans `comment` : le texte libre du ressenti n'est jamais lu par la fonction.
      const { data: feedback, error: feedbackError } = await db
        .from("workout_feedback")
        .select("difficulty,fatigue,enjoyment,pain,pain_area,pain_exercise_ids")
        .eq("workout_id", workoutId)
        .maybeSingle();
      if (feedbackError) throw feedbackError;

      const { data: adjustments, error: adjustmentsError } = await db
        .from("workout_adjustments")
        .select("source_workout_id,direction")
        .eq("plan_id", planId);
      if (adjustmentsError) throw adjustmentsError;

      return {
        plan_id: planId,
        workout,
        sets: sets.filter((s) => sourceExerciseIds.has(s.workout_exercise_id)),
        feedback: feedback
          ? {
            ...(feedback as FeedbackRecord),
            pain_exercise_ids: ((feedback as FeedbackRecord).pain_exercise_ids ?? []).map(Number),
          }
          : null,
        plan_workouts: planWorkouts,
        adjustments: ((adjustments ?? []) as { source_workout_id: number; direction: string }[])
          .map((a) => ({ source_workout_id: Number(a.source_workout_id), direction: a.direction })),
      };
    },
    // Aucun nom en base (profiles n'en contient pas) : rien à ajouter à `forbidden` ;
    // l'e-mail est de toute façon refusé par `assertNoPersonalData`.
    generate: (prompt, schema) => generateJSON(prompt, schema, { forbidden: [] }),
    async applyAdjustment(jwt, args) {
      const { error } = await clientFor(jwt).rpc("apply_workout_adjustment", args);
      // 23505 : contrainte unique (source_workout_id), ajustement enregistré entre-temps.
      if (error?.code === "23505") throw new AdjustmentExistsError();
      if (error) throw error;
    },
  })
);
