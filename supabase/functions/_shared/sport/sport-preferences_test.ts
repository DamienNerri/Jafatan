import { assertEquals } from "../ai/assert.ts";
import { parseSportPreferences } from "./sport-preferences.ts";

const VALID = {
  level: "intermediate",
  sessions_per_week: 3,
  session_minutes: 45,
  equipment: ["bodyweight", "dumbbells", "bodyweight"],
  disliked_exercises: ["Burpees", "  ", "burpees", "Fentes sautées"],
  fixed_activities: [{ weekday: "tuesday", name: "  Piscine ", minutes: 60 }],
  injuries: "  genou droit  ",
};

Deno.test("préférences sport valides : normalisées comme en Swift", () => {
  assertEquals(parseSportPreferences(VALID), {
    level: "intermediate",
    sessionsPerWeek: 3,
    sessionMinutes: 45,
    equipment: ["dumbbells", "bodyweight"],
    dislikedExercises: ["Burpees", "Fentes sautées"],
    fixedActivities: [{ weekday: "tuesday", name: "Piscine", minutes: 60 }],
    injuries: "genou droit",
  });
});

Deno.test("champs facultatifs absents ou null → valeurs par défaut", () => {
  const { disliked_exercises: _d, fixed_activities: _f, injuries: _i, ...rest } = VALID;
  const p = parseSportPreferences({ ...rest, injuries: null });
  assertEquals(p?.dislikedExercises, []);
  assertEquals(p?.fixedActivities, []);
  assertEquals(p?.injuries, "");
});

Deno.test("clé inconnue ignorée (comme le décodage Swift)", () => {
  assertEquals(parseSportPreferences({ ...VALID, couleur: "orange" }) !== null, true);
});

Deno.test("bornes incluses : 1 et 7 séances, 10 et 180 min, 14 activités, 24 h par jour", () => {
  for (const n of [1, 7]) {
    assertEquals(parseSportPreferences({ ...VALID, sessions_per_week: n }) !== null, true);
  }
  for (const m of [10, 180]) {
    assertEquals(parseSportPreferences({ ...VALID, session_minutes: m }) !== null, true);
  }
  const fourteen = Array.from({ length: 14 }, (_, i) => ({
    weekday: "monday",
    name: `Activité ${i}`,
    minutes: 5,
  }));
  assertEquals(parseSportPreferences({ ...VALID, fixed_activities: fourteen }) !== null, true);
  const fullDay = [
    { weekday: "sunday", name: "Rando", minutes: 600 },
    { weekday: "sunday", name: "Vélo", minutes: 600 },
    { weekday: "sunday", name: "Yoga", minutes: 240 },
  ];
  assertEquals(parseSportPreferences({ ...VALID, fixed_activities: fullDay }) !== null, true);
  assertEquals(
    parseSportPreferences({
      ...VALID,
      injuries: "a".repeat(200),
      disliked_exercises: ["a".repeat(50)],
    }) !==
      null,
    true,
  );
});

const invalid: [string, unknown][] = [
  ["absent (undefined)", undefined],
  ["null", null],
  ["{} (valeur par défaut du serveur)", {}],
  ["tableau", []],
  ["chaîne", "beginner"],
  ["niveau inconnu", { ...VALID, level: "expert" }],
  ["niveau absent", { ...VALID, level: undefined }],
  ["0 séance", { ...VALID, sessions_per_week: 0 }],
  ["8 séances", { ...VALID, sessions_per_week: 8 }],
  ["séances non entières", { ...VALID, sessions_per_week: 2.5 }],
  ["séances en texte", { ...VALID, sessions_per_week: "3" }],
  ["9 minutes", { ...VALID, session_minutes: 9 }],
  ["181 minutes", { ...VALID, session_minutes: 181 }],
  ["aucun matériel", { ...VALID, equipment: [] }],
  ["matériel inconnu", { ...VALID, equipment: ["rameur"] }],
  ["matériel absent", { ...VALID, equipment: undefined }],
  ["exercice détesté trop long", { ...VALID, disliked_exercises: ["a".repeat(51)] }],
  ["trop d'exercices détestés", {
    ...VALID,
    disliked_exercises: Array.from({ length: 31 }, (_, i) => `exercice ${i}`),
  }],
  ["exercice détesté non texte", { ...VALID, disliked_exercises: [3] }],
  ["15 activités fixes", {
    ...VALID,
    fixed_activities: Array.from({ length: 15 }, () => ({
      weekday: "monday",
      name: "Yoga",
      minutes: 5,
    })),
  }],
  ["activité : jour inconnu", {
    ...VALID,
    fixed_activities: [{ weekday: "lundi", name: "Yoga", minutes: 30 }],
  }],
  ["activité : nom vide", {
    ...VALID,
    fixed_activities: [{ weekday: "monday", name: "   ", minutes: 30 }],
  }],
  ["activité : nom trop long", {
    ...VALID,
    fixed_activities: [{ weekday: "monday", name: "a".repeat(51), minutes: 30 }],
  }],
  ["activité : 4 minutes", {
    ...VALID,
    fixed_activities: [{ weekday: "monday", name: "Yoga", minutes: 4 }],
  }],
  ["activité : 601 minutes", {
    ...VALID,
    fixed_activities: [{ weekday: "monday", name: "Yoga", minutes: 601 }],
  }],
  ["activités : plus de 24 h le même jour", {
    ...VALID,
    fixed_activities: [
      { weekday: "monday", name: "A", minutes: 600 },
      { weekday: "monday", name: "B", minutes: 600 },
      { weekday: "monday", name: "C", minutes: 241 },
    ],
  }],
  ["activités pas en tableau", { ...VALID, fixed_activities: { weekday: "monday" } }],
  ["douleurs trop longues", { ...VALID, injuries: "a".repeat(201) }],
  ["douleurs non texte", { ...VALID, injuries: 12 }],
];

for (const [label, raw] of invalid) {
  Deno.test(`préférences sport invalides (${label}) → null`, () => {
    assertEquals(parseSportPreferences(raw), null);
  });
}
