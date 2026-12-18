import { assertEquals } from "../ai/assert.ts";
import {
  AdjustableWorkout,
  AdjustContext,
  changedWorkouts,
  checkAdjustment,
  decideDirection,
  DoneSetRecord,
  ExerciseRecord,
  fallbackAdjustment,
  FeedbackRecord,
  isGentlerThan,
  maxDeloadedVolume,
  maxIncreasedLoad,
  maxIncreasedVolume,
  missedRepsPercent,
  PAIN_HEALTH_ADVICE,
  painHealthMessage,
  remainingWorkouts,
  removedPainfulCount,
  toAdjustable,
  WorkoutRecord,
} from "./adjust.ts";
import { DELOAD_PERCENT, MAX_WEEKLY_PROGRESSION_PERCENT } from "./limits.ts";
import type { DraftExercise } from "./schema.ts";

// --- Garde-fous ------------------------------------------------------------------------------

Deno.test("garde-fous : +10 % au plus par semaine, baisse d'au moins 10 %", () => {
  assertEquals(MAX_WEEKLY_PROGRESSION_PERCENT, 10);
  assertEquals(DELOAD_PERCENT, 10);
  assertEquals(maxIncreasedVolume(30), 33);
  assertEquals(maxIncreasedVolume(1), 1);
  assertEquals(maxIncreasedLoad(16), 17.6);
  assertEquals(maxIncreasedLoad(40), 44);
  assertEquals(maxIncreasedLoad(12.5), 13.7);
});

// --- Direction -------------------------------------------------------------------------------

const exRec = (
  id: number,
  sets: number,
  reps: number,
  load: number | null = null,
): ExerciseRecord => ({
  id,
  position: id,
  exercise_name: `Exercice ${id}`,
  sets,
  reps,
  planned_load_kg: load,
  rest_seconds: 60,
});
const done = (exerciseId: number, setNumber: number, reps: number): DoneSetRecord => ({
  workout_exercise_id: exerciseId,
  set_number: setNumber,
  reps_done: reps,
  load_kg: null,
});
const feedback = (o: Partial<FeedbackRecord> = {}): FeedbackRecord => ({
  difficulty: 3,
  fatigue: 2,
  enjoyment: 4,
  pain: false,
  pain_area: null,
  pain_exercise_ids: [],
  ...o,
});

const EXERCISES = [exRec(1, 2, 10, 40), exRec(2, 1, 12)];
const ALL_DONE = [done(1, 1, 10), done(1, 2, 10), done(2, 1, 12)];

Deno.test("répétitions ratées : séries absentes à 0, dépassement non compensé", () => {
  assertEquals(missedRepsPercent(EXERCISES, ALL_DONE), 0);
  assertEquals(missedRepsPercent(EXERCISES, [done(1, 1, 10), done(1, 2, 15)]), 37.5);
  assertEquals(missedRepsPercent([], []), null);
});

Deno.test("direction : douleur > dur > facile > rien", () => {
  assertEquals(
    decideDirection(feedback({ pain: true, difficulty: 1 }), EXERCISES, ALL_DONE, false),
    "pain",
  );
  assertEquals(decideDirection(feedback({ difficulty: 5 }), EXERCISES, ALL_DONE, false), "down");
  assertEquals(decideDirection(feedback({ fatigue: 4 }), EXERCISES, ALL_DONE, false), "down");
  // 8 répétitions ratées sur 32 = 25 % ≥ 20 %.
  assertEquals(
    decideDirection(feedback(), EXERCISES, [done(1, 1, 10), done(1, 2, 2), done(2, 1, 12)], false),
    "down",
  );
  assertEquals(decideDirection(feedback({ difficulty: 3 }), EXERCISES, ALL_DONE, false), "up");
  assertEquals(decideDirection(feedback({ difficulty: 4 }), EXERCISES, ALL_DONE, false), "none");
  // Une répétition ratée : pas « facile ».
  assertEquals(
    decideDirection(feedback(), EXERCISES, [done(1, 1, 10), done(1, 2, 9), done(2, 1, 12)], false),
    "none",
  );
});

Deno.test("direction : une seule hausse par programme (+10 % au plus par semaine)", () => {
  assertEquals(decideDirection(feedback({ difficulty: 1 }), EXERCISES, ALL_DONE, true), "none");
  // La baisse reste toujours possible.
  assertEquals(decideDirection(feedback({ difficulty: 5 }), EXERCISES, ALL_DONE, true), "down");
});

// --- Séances restantes -----------------------------------------------------------------------

function workoutRec(id: number, date: string, o: Partial<WorkoutRecord> = {}): WorkoutRecord {
  return {
    id,
    scheduled_on: date,
    kind: "strength",
    is_fixed_activity: false,
    duration_minutes: 45,
    status: "planned",
    exercises: [exRec(id * 10, 3, 10)],
    has_done_sets: false,
    ...o,
  };
}

Deno.test("séances restantes : seulement prévues, après la source, ni fixes ni commencées", () => {
  const source = workoutRec(2, "2026-12-22", { status: "done" });
  const plan = [
    workoutRec(1, "2026-12-21"),
    source,
    workoutRec(5, "2026-12-25"),
    workoutRec(3, "2026-12-23", { status: "done" }),
    workoutRec(4, "2026-12-24", { kind: "fixed_activity", is_fixed_activity: true, exercises: [] }),
    workoutRec(6, "2026-12-26", { has_done_sets: true }),
    workoutRec(7, "2026-12-27", { status: "skipped" }),
    workoutRec(8, "2026-12-23"),
    workoutRec(9, "2026-12-27", { exercises: [] }),
  ];
  assertEquals(remainingWorkouts(source, plan).map((w) => w.id), [8, 5]);
});

// --- Contrôle de la proposition --------------------------------------------------------------

const ex = (name: string, sets: number, reps: number, load?: number): DraftExercise =>
  load === undefined
    ? { name, sets, reps, rest_seconds: 60 }
    : { name, sets, reps, rest_seconds: 60, load_kg: load };

const CURRENT: AdjustableWorkout[] = [
  { workout_id: 12, exercises: [ex("Squat goblet", 3, 10, 16), ex("Pompes", 3, 10)] },
  { workout_id: 15, exercises: [ex("Vélo 20 min", 1, 1), ex("Fentes", 3, 10)] },
];

const ctx = (o: Partial<AdjustContext> = {}): AdjustContext => ({
  direction: "up",
  level: "beginner",
  dislikedExercises: ["Burpees"],
  painfulExercises: [],
  ...o,
});

function check(workouts: AdjustableWorkout[], c: AdjustContext): string[] {
  return checkAdjustment({ workouts }, CURRENT, c).problems;
}

Deno.test("hausse : +10 % de charge OU de volume acceptés", () => {
  const draft = [
    { workout_id: 12, exercises: [ex("Squat goblet", 3, 10, 17.5), ex("Pompes", 3, 11)] },
    { workout_id: 15, exercises: [ex("Vélo 20 min", 1, 1), ex("Fentes", 3, 11)] },
  ];
  assertEquals(check(draft, ctx()), []);
  const volumeOnly = [
    { workout_id: 12, exercises: [ex("Squat goblet", 3, 11, 16), ex("Pompes", 3, 10)] },
    CURRENT[1],
  ];
  assertEquals(check(volumeOnly, ctx()), []);
});

Deno.test("hausse : charge ET volume sur un même exercice refusés (≈ +21 %)", () => {
  // 3 × 10 à 16 kg → 3 × 11 à 17,5 kg : 480 → 577,5 kg soulevés.
  const draft = [
    { workout_id: 12, exercises: [ex("Squat goblet", 3, 11, 17.5), ex("Pompes", 3, 10)] },
    CURRENT[1],
  ];
  const problems = check(draft, ctx());
  assertEquals(problems.length, 1);
  assertEquals(problems[0].includes("charge OU les séries × répétitions, pas les deux"), true);
});

Deno.test("toutes directions : repos jamais réduit", () => {
  const shorter = (rest: number) => [
    {
      workout_id: 12,
      exercises: [{ ...ex("Squat goblet", 2, 10, 16), rest_seconds: rest }, ex("Pompes", 3, 8)],
    },
    { workout_id: 15, exercises: [ex("Vélo 20 min", 1, 1), ex("Fentes", 2, 10)] },
  ];
  for (const direction of ["up", "down", "pain"] as const) {
    const problems = check(shorter(0), ctx({ direction }));
    assertEquals(
      problems.some((p) => p.includes("repos de 0 s, 60 s au moins")),
      true,
      direction,
    );
  }
  // Repos allongé : accepté.
  assertEquals(check(shorter(90), ctx({ direction: "down" })), []);
});

Deno.test("hausse : au-delà de +10 % refusé (charge, volume, nouvelle charge, ajout, retrait)", () => {
  const draft = [
    {
      workout_id: 12,
      exercises: [ex("Squat goblet", 4, 10, 18), ex("Pompes", 3, 10, 5), ex("Gainage", 1, 1)],
    },
    { workout_id: 15, exercises: [ex("Fentes", 3, 10)] },
  ];
  const problems = check(draft, ctx());
  assertEquals(problems.length, 6);
  assertEquals(problems.some((p) => p.includes("pas les deux")), true);
  assertEquals(problems.some((p) => p.includes("charge de 18 kg, 17.6 kg au plus")), true);
  assertEquals(problems.some((p) => p.includes("4 × 10, 33 répétitions au plus")), true);
  assertEquals(problems.some((p) => p.includes("n'ajoute pas de charge")), true);
  assertEquals(problems.some((p) => p.includes("nouvel exercice interdit")), true);
  assertEquals(problems.some((p) => p.includes("garde tous les exercices")), true);
});

Deno.test("toutes directions : séances inconnues, manquantes, doublons, bornes, détestés", () => {
  const draft = [
    { workout_id: 12, exercises: [ex("Squat goblet", 6, 10, 16), ex("Pompes", 3, 10)] },
    { workout_id: 12, exercises: [] },
    { workout_id: 99, exercises: [ex("Squat", 3, 10)] },
  ];
  const problems = check(draft, ctx());
  assertEquals(problems.some((p) => p.includes("6 séries, attendu de 1 à 5")), true);
  assertEquals(problems.some((p) => p.includes("Séance 12 : une seule entrée")), true);
  assertEquals(problems.some((p) => p.includes("Séance 99 : séance inconnue")), true);
  assertEquals(problems.some((p) => p.includes("Séance 15 : manquante")), true);

  const disliked = checkAdjustment(
    { workouts: [{ workout_id: 12, exercises: [ex("Burpees", 1, 10)] }] },
    [{ workout_id: 12, exercises: [ex("Burpees", 2, 10)] }],
    ctx({ direction: "down" }),
  ).problems;
  assertEquals(disliked.some((p) => p.includes("exercice détesté")), true);
});

Deno.test("baisse : volume de chaque séance ≤ 90 %, aucune hausse ni nouvel exercice", () => {
  const ok = [
    { workout_id: 12, exercises: [ex("Squat goblet", 2, 10, 16), ex("Pompes", 3, 8)] },
    // 1 × 1 ne peut pas baisser : retirer une série par exercice suffit.
    { workout_id: 15, exercises: [ex("Vélo 20 min", 1, 1), ex("Fentes", 2, 10)] },
  ];
  assertEquals(check(ok, ctx({ direction: "down" })), []);

  const tooMuch = [
    // 60 → 54 au plus : 3 × 10 + 3 × 9 = 57 refusé.
    { workout_id: 12, exercises: [ex("Squat goblet", 3, 10, 16), ex("Pompes", 3, 9)] },
    {
      workout_id: 15,
      exercises: [ex("Vélo 20 min", 1, 1), ex("Fentes", 2, 10, 5), ex("Gainage", 1, 1)],
    },
  ];
  const problems = check(tooMuch, ctx({ direction: "down" }));
  assertEquals(problems.some((p) => p.includes("volume de 57 répétitions, 54 au plus")), true);
  assertEquals(problems.some((p) => p.includes("n'ajoute pas de charge")), true);
  assertEquals(problems.some((p) => p.includes("nouvel exercice interdit")), true);
  assertEquals(maxDeloadedVolume(CURRENT[0].exercises), 54);
  assertEquals(maxDeloadedVolume([ex("Vélo", 1, 1)]), 1);
});

Deno.test("douleur : exercice douloureux retiré, remplacement doux accepté, aucune hausse", () => {
  const c = ctx({ direction: "pain", painfulExercises: ["Squat"] });
  const ok = [
    { workout_id: 12, exercises: [ex("Pont fessier", 3, 10), ex("Pompes", 3, 10)] },
    { workout_id: 15, exercises: [] },
  ];
  assertEquals(check(ok, c), []);

  const kept = [
    { workout_id: 12, exercises: [ex("Squat goblet", 2, 10, 12), ex("Pompes", 3, 10)] },
    { workout_id: 15, exercises: [ex("Vélo 20 min", 1, 1), ex("Fentes", 3, 10)] },
  ];
  assertEquals(check(kept, c).some((p) => p.includes("signalé douloureux")), true);

  const more = [
    {
      workout_id: 12,
      exercises: [ex("Pont fessier", 3, 10), ex("Gainage", 2, 1), ex("Pompes", 3, 11)],
    },
    { workout_id: 15, exercises: [ex("Vélo 20 min", 1, 1), ex("Fentes", 3, 10)] },
  ];
  const problems = check(more, c);
  assertEquals(problems.some((p) => p.includes("2 exercice(s) ajouté(s) pour 1 retiré(s)")), true);
  assertEquals(problems.some((p) => p.includes("8 séries au total, 6 au plus")), true);
  assertEquals(problems.some((p) => p.includes("3 × 11, 30 répétitions au plus")), true);
});

Deno.test("douleur : remplacement jamais plus intense que l'exercice retiré", () => {
  const c = ctx({ direction: "pain", painfulExercises: ["Squat"] });
  const replaced = (e: DraftExercise) => [
    { workout_id: 12, exercises: [e, ex("Pompes", 3, 10)] },
    CURRENT[1],
  ];
  const tooHard = "remplacement plus intense";
  // Squat goblet 3 × 10 à 16 kg, 60 s de repos.
  assertEquals(check(replaced(ex("Pont fessier", 3, 10, 16)), c), []);
  assertEquals(check(replaced(ex("Pont fessier", 2, 10)), c), []);
  assertEquals(
    check(replaced(ex("Pont fessier", 3, 10, 100)), c).some((p) => p.includes(tooHard)),
    true,
  );
  assertEquals(
    check(replaced(ex("Pont fessier", 1, 50)), c).some((p) => p.includes(tooHard)),
    true,
  );
  assertEquals(
    check(replaced({ ...ex("Pont fessier", 3, 10), rest_seconds: 30 }), c)
      .some((p) => p.includes(tooHard)),
    true,
  );

  // Exercice retiré au poids du corps : aucune charge pour le remplacement.
  assertEquals(isGentlerThan(ex("Gainage", 3, 10, 5), ex("Pompes", 3, 10)), false);
  assertEquals(isGentlerThan(ex("Gainage", 3, 10), ex("Pompes", 3, 10)), true);

  // Deux retraits, deux ajouts : chaque ajout doit trouver son propre exercice retiré.
  const two = checkAdjustment(
    {
      workouts: [{
        workout_id: 1,
        exercises: [ex("Pont fessier", 3, 10, 16), ex("Gainage", 3, 10, 16)],
      }],
    },
    [{ workout_id: 1, exercises: [ex("Squat goblet", 3, 10, 16), ex("Pompes", 3, 10)] }],
    ctx({ direction: "pain", painfulExercises: ["Squat goblet", "Pompes"] }),
  ).problems;
  assertEquals(two.filter((p) => p.includes(tooHard)).length, 1);
});

Deno.test("douleur : message fidèle à ce qui a été fait, conseil santé toujours présent", () => {
  assertEquals(PAIN_HEALTH_ADVICE.includes("professionnel de santé"), true);
  const removed = painHealthMessage(1, 1);
  const adapted = painHealthMessage(0, 2);
  const nothing = painHealthMessage(0, 0);
  for (const m of [removed, adapted, nothing]) assertEquals(m.endsWith(PAIN_HEALTH_ADVICE), true);
  assertEquals(removed.includes("retiré les exercices concernés"), true);
  assertEquals(adapted.includes("adapté tes prochaines séances"), true);
  assertEquals(adapted.includes("retiré") || adapted.includes("allégé"), false);
  assertEquals(nothing.includes("retiré") || nothing.includes("adapté"), false);

  const painful = ["squat goblet"];
  const withoutSquat = {
    workouts: [{ workout_id: 12, exercises: [ex("Pompes", 3, 10)] }, CURRENT[1]],
  };
  assertEquals(removedPainfulCount(CURRENT, withoutSquat, painful), 1);
  assertEquals(removedPainfulCount(CURRENT, { workouts: CURRENT }, painful), 0);
  assertEquals(removedPainfulCount(CURRENT, null, painful), 0);
  // Zone seule (aucun exercice coché) : rien n'est compté comme retiré.
  assertEquals(removedPainfulCount(CURRENT, withoutSquat, []), 0);
});

// --- Repli en code ---------------------------------------------------------------------------

Deno.test("repli : baisse = une série de moins (au moins une), accepté par le contrôle", () => {
  const c = ctx({ direction: "down" });
  const fallback = fallbackAdjustment(CURRENT, c)!;
  assertEquals(fallback.workouts[0].exercises.map((e) => e.sets), [2, 2]);
  assertEquals(fallback.workouts[1].exercises.map((e) => e.sets), [1, 2]);
  assertEquals(checkAdjustment(fallback, CURRENT, c).problems, []);
});

Deno.test("repli : douleur = exercices douloureux retirés, accepté par le contrôle", () => {
  const c = ctx({ direction: "pain", painfulExercises: ["squat goblet", "Fentes"] });
  const fallback = fallbackAdjustment(CURRENT, c)!;
  assertEquals(fallback.workouts[0].exercises.map((e) => e.name), ["Pompes"]);
  assertEquals(fallback.workouts[1].exercises.map((e) => e.name), ["Vélo 20 min"]);
  assertEquals(checkAdjustment(fallback, CURRENT, c).problems, []);
});

Deno.test("repli : jamais de hausse sans proposition contrôlée", () => {
  assertEquals(fallbackAdjustment(CURRENT, ctx({ direction: "up" })), null);
});

Deno.test("séances modifiées seulement", () => {
  const draft = {
    workouts: [
      CURRENT[0],
      { workout_id: 15, exercises: [ex("Vélo 20 min", 1, 1), ex("Fentes", 2, 10)] },
    ],
  };
  assertEquals(changedWorkouts(draft, CURRENT).map((w) => w.workout_id), [15]);
});

Deno.test("conversion d'une séance : exercices dans l'ordre, charge numérique", () => {
  const w = workoutRec(3, "2026-12-23", {
    exercises: [
      { ...exRec(2, 3, 12), position: 2, exercise_name: "Pompes" },
      { ...exRec(1, 3, 10, 16), position: 1, exercise_name: "Squat" },
    ],
  });
  assertEquals(toAdjustable(w), {
    workout_id: 3,
    exercises: [
      { name: "Squat", sets: 3, reps: 10, rest_seconds: 60, load_kg: 16 },
      { name: "Pompes", sets: 3, reps: 12, rest_seconds: 60 },
    ],
  });
});
