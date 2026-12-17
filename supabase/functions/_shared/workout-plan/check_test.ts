import { assertEquals, assertStringIncludes } from "../ai/assert.ts";
import { parseSportPreferences, SportPreferences } from "../sport/sport-preferences.ts";
import {
  checkPlan,
  dateOf,
  isDislikedMatch,
  isMonday,
  planWeek,
  weekDates,
  WorkoutPlanContext,
} from "./check.ts";
import {
  DURATION_TOLERANCE_PERCENT,
  durationRange,
  MAX_EXERCISES_PER_SESSION,
  MAX_SETS_PER_EXERCISE,
  MAX_SETS_PER_SESSION,
  MIN_REST_DAYS,
} from "./limits.ts";
import { DraftExercise, DraftWorkout, normalizeDraft, WorkoutPlanDraft } from "./schema.ts";

const MONDAY = "2026-12-21";

function prefs(o: Record<string, unknown> = {}): SportPreferences {
  const p = parseSportPreferences({
    level: "beginner",
    sessions_per_week: 3,
    session_minutes: 45,
    equipment: ["bodyweight"],
    disliked_exercises: ["Burpees", "Fentes sautées"],
    fixed_activities: [{ weekday: "tuesday", name: "Piscine", minutes: 60 }],
    injuries: "",
    ...o,
  });
  if (!p) throw new Error("préférences de test invalides");
  return p;
}

function context(p = prefs()): WorkoutPlanContext {
  const week = planWeek(p, MONDAY);
  if (!week) throw new Error("semaine sans repos");
  return {
    weekStart: MONDAY,
    level: p.level,
    sessionMinutes: p.sessionMinutes,
    week,
    dislikedExercises: p.dislikedExercises,
  };
}

const ex = (name: string, sets = 3, reps = 10, load_kg?: number): DraftExercise =>
  load_kg === undefined
    ? { name, sets, reps, rest_seconds: 60 }
    : { name, sets, reps, rest_seconds: 60, load_kg };

function workout(date: string, exercises?: DraftExercise[], duration = 45): DraftWorkout {
  return {
    date,
    kind: "strength",
    duration_minutes: duration,
    exercises: exercises ?? [ex("Montées de genoux 5 min", 1, 1), ex("Squats"), ex("Pompes")],
  };
}

// Lundi, mercredi, vendredi (mardi = piscine).
function validDraft(): WorkoutPlanDraft {
  return { workouts: [workout("2026-12-21"), workout("2026-12-23"), workout("2026-12-25")] };
}

// --- Constantes garde-fous ------------------------------------------------------------------

Deno.test("garde-fous de volume : valeurs figées (ne jamais les relever sans ticket)", () => {
  assertEquals(MAX_SETS_PER_SESSION, { beginner: 12, intermediate: 18, advanced: 24 });
  assertEquals(MAX_SETS_PER_EXERCISE, 5);
  assertEquals(MAX_EXERCISES_PER_SESSION, 8);
  assertEquals(MIN_REST_DAYS, 1);
  assertEquals(DURATION_TOLERANCE_PERCENT, 10);
});

Deno.test("durées acceptées : ± 10 % arrondi vers l'intérieur", () => {
  assertEquals(durationRange(45), { min: 41, max: 49 });
  assertEquals(durationRange(10), { min: 9, max: 11 });
  assertEquals(durationRange(30), { min: 27, max: 33 });
  assertEquals(durationRange(180), { min: 162, max: 198 });
});

// --- Semaine -------------------------------------------------------------------------------

Deno.test("dates de la semaine et lundi", () => {
  assertEquals(weekDates(MONDAY), [
    "2026-12-21",
    "2026-12-22",
    "2026-12-23",
    "2026-12-24",
    "2026-12-25",
    "2026-12-26",
    "2026-12-27",
  ]);
  assertEquals(dateOf(MONDAY, "sunday"), "2026-12-27");
  assertEquals(isMonday(MONDAY), true);
  assertEquals(isMonday("2026-12-22"), false);
  // Passage d'année.
  assertEquals(weekDates("2026-12-28")[6], "2027-01-03");
});

Deno.test("activité fixe placée à son jour, jamais un jour libre", () => {
  const w = planWeek(prefs(), MONDAY)!;
  assertEquals(w.fixed, [{ date: "2026-12-22", name: "Piscine", minutes: 60 }]);
  assertEquals(w.freeDates.includes("2026-12-22"), false);
  assertEquals(w.freeDates.length, 6);
  assertEquals(w.sessionsToGenerate, 3);
  assertEquals(w.capped, false);
});

Deno.test("7 séances demandées sans activité fixe : plafonné à 6 pour garder un repos", () => {
  const w = planWeek(prefs({ sessions_per_week: 7, fixed_activities: [] }), MONDAY)!;
  assertEquals(w.sessionsToGenerate, 6);
  assertEquals(w.capped, true);
});

Deno.test("activités fixes sur 6 jours : aucune séance générée, le dernier jour reste repos", () => {
  const days = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday"];
  const w = planWeek(
    prefs({ fixed_activities: days.map((weekday) => ({ weekday, name: "Yoga", minutes: 30 })) }),
    MONDAY,
  )!;
  assertEquals(w.sessionsToGenerate, 0);
  assertEquals(w.capped, true);
  assertEquals(w.freeDates, ["2026-12-27"]);
});

Deno.test("activités fixes sur les 7 jours : aucun repos possible → null", () => {
  const days = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"];
  const p = prefs({
    fixed_activities: days.map((weekday) => ({ weekday, name: "Yoga", minutes: 30 })),
  });
  assertEquals(planWeek(p, MONDAY), null);
});

// --- Contrôle du programme -----------------------------------------------------------------

Deno.test("programme valide : aucun problème", () => {
  assertEquals(checkPlan(validDraft(), context()).problems, []);
});

Deno.test("exercice détesté rejeté (casse, accents et variante ignorés)", () => {
  const d = validDraft();
  d.workouts[0].exercises.push(ex("BURPEES avec pompe"));
  d.workouts[1].exercises.push(ex("fentes sautees"));
  const problems = checkPlan(d, context()).problems;
  assertEquals(problems.length, 2);
  assertStringIncludes(problems[0], "exercice détesté");
});

Deno.test("séance placée le jour d'une activité fixe : rejetée", () => {
  const d = validDraft();
  d.workouts[0].date = "2026-12-22";
  assertStringIncludes(checkPlan(d, context()).problems.join("\n"), "réservé à une activité fixe");
});

Deno.test("date hors semaine, deux séances le même jour : rejetées", () => {
  const d = validDraft();
  d.workouts[0].date = "2026-12-28";
  d.workouts[2].date = "2026-12-23";
  const all = checkPlan(d, context()).problems.join("\n");
  assertStringIncludes(all, "hors de la semaine");
  assertStringIncludes(all, "une seule séance par jour");
});

Deno.test("nombre de séances différent : rejeté", () => {
  const d = validDraft();
  d.workouts.pop();
  assertStringIncludes(checkPlan(d, context()).problems[0], "exactement 3 séance(s), reçu 2");
});

Deno.test("durée hors de ± 10 % : rejetée ; bornes incluses acceptées", () => {
  const d = validDraft();
  d.workouts[0].duration_minutes = 41;
  d.workouts[1].duration_minutes = 49;
  assertEquals(checkPlan(d, context()).problems, []);
  d.workouts[2].duration_minutes = 50;
  assertStringIncludes(checkPlan(d, context()).problems[0], "attendu entre 41 et 49 min");
});

Deno.test("volume excessif : séries totales au-delà du niveau débutant (12)", () => {
  const d = validDraft();
  // 1 + 3 × 4 = 13 séries.
  d.workouts[0].exercises = [
    ex("Échauffement 5 min", 1, 1),
    ex("Squats", 4),
    ex("Pompes", 4),
    ex("Gainage", 4),
  ];
  assertStringIncludes(checkPlan(d, context()).problems[0], "13 séries au total, 12 au plus");
  // Le même programme passe au niveau intermédiaire (18).
  assertEquals(checkPlan(d, context(prefs({ level: "intermediate" }))).problems, []);
});

Deno.test("volume excessif : trop de séries par exercice, trop d'exercices, aucun exercice", () => {
  const d = validDraft();
  d.workouts[0].exercises = [ex("Squats", 6)];
  d.workouts[1].exercises = Array.from({ length: 9 }, (_, i) => ex(`Exercice ${i}`, 1));
  d.workouts[2].exercises = [];
  const all = checkPlan(d, context(prefs({ level: "advanced" }))).problems.join("\n");
  assertStringIncludes(all, "6 séries, attendu de 1 à 5");
  assertStringIncludes(all, "9 exercice(s), attendu de 1 à 8");
  assertStringIncludes(all, "0 exercice(s)");
});

Deno.test("bornes SQL : répétitions, repos, charge, nom", () => {
  const d = validDraft();
  d.workouts[0].exercises = [
    { name: "Squats", sets: 2, reps: 0, rest_seconds: 60 },
    { name: "Pompes", sets: 2, reps: 101, rest_seconds: 601 },
    { name: "Soulevé de terre", sets: 2, reps: 5, rest_seconds: 90, load_kg: 501 },
    { name: "x".repeat(81), sets: 1, reps: 5, rest_seconds: 0 },
  ];
  const all = checkPlan(d, context()).problems.join("\n");
  assertStringIncludes(all, "0 répétitions");
  assertStringIncludes(all, "101 répétitions");
  assertStringIncludes(all, "repos de 601 s");
  assertStringIncludes(all, "charge de 501 kg");
  assertStringIncludes(all, "nom vide ou trop long");
});

Deno.test("7 séances demandées : un programme sans repos est rejeté", () => {
  const ctx = context(prefs({ sessions_per_week: 7, fixed_activities: [] }));
  const d: WorkoutPlanDraft = { workouts: weekDates(MONDAY).map((date) => workout(date)) };
  const all = checkPlan(d, ctx).problems.join("\n");
  assertStringIncludes(all, "exactement 6 séance(s), reçu 7");
  assertStringIncludes(all, "au moins 1 jour de repos");
});

Deno.test("normalisation : espaces retirés, charge arrondie à 0,1 kg comme numeric(5,1)", () => {
  const d = normalizeDraft({
    workouts: [{
      date: " 2026-12-21 ",
      kind: "strength",
      duration_minutes: 45,
      exercises: [{
        name: "  Développé   couché ",
        sets: 3,
        reps: 8,
        rest_seconds: 90,
        load_kg: 22.46,
      }],
    }],
  });
  assertEquals(d.workouts[0].date, "2026-12-21");
  assertEquals(d.workouts[0].exercises[0], {
    name: "Développé couché",
    sets: 3,
    reps: 8,
    rest_seconds: 90,
    load_kg: 22.5,
  });
});

Deno.test("exercice détesté : inclusion du nom, mot entier pour un nom très court", () => {
  assertEquals(isDislikedMatch("burpees avec pompe", "burpee"), true);
  assertEquals(isDislikedMatch("pompes", "burpee"), false);
  assertEquals(isDislikedMatch("squats", "a"), false);
  assertEquals(isDislikedMatch("gainage planche a", "a"), true);
  assertEquals(isDislikedMatch("tirage", "ab"), false);
});
