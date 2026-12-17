import { assertEquals } from "../ai/assert.ts";
import { foldText, normalizedFoods, parseFoodPreferences } from "./food-preferences.ts";

const VALID = {
  diet: "omnivore",
  refused_foods: ["Brocoli", "  ", "brocoli", "Épinards"],
  allergens: ["milk", "gluten", "milk"],
  other_intolerances: "  kiwi  ",
  max_cooking_minutes: 30,
  budget: "normal",
  batch_cooking: true,
  meals_per_day: 3,
};

Deno.test("préférences valides : normalisées comme en Swift", () => {
  assertEquals(parseFoodPreferences(VALID), {
    diet: "omnivore",
    refusedFoods: ["Brocoli", "Épinards"],
    allergens: ["gluten", "milk"],
    otherIntolerances: "kiwi",
    maxCookingMinutes: 30,
    budget: "normal",
    batchCooking: true,
    mealsPerDay: 3,
  });
});

Deno.test("champs facultatifs absents ou null → valeurs par défaut", () => {
  const { refused_foods: _r, allergens: _a, other_intolerances: _o, ...rest } = VALID;
  const p = parseFoodPreferences({ ...rest, allergens: null });
  assertEquals(p?.refusedFoods, []);
  assertEquals(p?.allergens, []);
  assertEquals(p?.otherIntolerances, "");
});

Deno.test("clé inconnue ignorée (comme le décodage Swift)", () => {
  assertEquals(parseFoodPreferences({ ...VALID, couleur: "orange" }) !== null, true);
});

const invalid: [string, unknown][] = [
  ["absent (undefined)", undefined],
  ["null", null],
  ["{} (valeur par défaut du serveur)", {}],
  ["tableau", []],
  ["chaîne", "omnivore"],
  ["régime inconnu", { ...VALID, diet: "carnivore" }],
  ["régime absent", { ...VALID, diet: undefined }],
  ["allergène inconnu", { ...VALID, allergens: ["milk", "kiwi"] }],
  ["allergènes pas en tableau", { ...VALID, allergens: "milk" }],
  ["budget inconnu", { ...VALID, budget: "luxe" }],
  ["batch_cooking non booléen", { ...VALID, batch_cooking: "oui" }],
  ["batch_cooking absent", { ...VALID, batch_cooking: undefined }],
  ["2 repas par jour", { ...VALID, meals_per_day: 2 }],
  ["6 repas par jour", { ...VALID, meals_per_day: 6 }],
  ["repas par jour non entier", { ...VALID, meals_per_day: 3.5 }],
  ["repas par jour en texte", { ...VALID, meals_per_day: "3" }],
  ["0 minute de cuisine", { ...VALID, max_cooking_minutes: 0 }],
  ["241 minutes de cuisine", { ...VALID, max_cooking_minutes: 241 }],
  ["autres intolérances trop longues", { ...VALID, other_intolerances: "a".repeat(201) }],
  ["autres intolérances non texte", { ...VALID, other_intolerances: 12 }],
  ["aliment refusé trop long", { ...VALID, refused_foods: ["a".repeat(51)] }],
  ["trop d'aliments refusés", {
    ...VALID,
    refused_foods: Array.from({ length: 31 }, (_, i) => `aliment ${i}`),
  }],
  ["aliment refusé non texte", { ...VALID, refused_foods: ["pomme", 3] }],
];

for (const [label, raw] of invalid) {
  Deno.test(`préférences invalides (${label}) → null`, () => {
    assertEquals(parseFoodPreferences(raw), null);
  });
}

Deno.test("bornes incluses : 1 et 240 minutes, 3 et 5 repas, 200 et 50 caractères, 30 aliments", () => {
  for (const minutes of [1, 240]) {
    assertEquals(parseFoodPreferences({ ...VALID, max_cooking_minutes: minutes }) !== null, true);
  }
  for (const meals of [3, 5]) {
    assertEquals(parseFoodPreferences({ ...VALID, meals_per_day: meals }) !== null, true);
  }
  const edge = {
    ...VALID,
    other_intolerances: "é".repeat(200),
    refused_foods: Array.from({ length: 30 }, (_, i) => `${i}`.padEnd(50, "x")),
  };
  assertEquals(parseFoodPreferences(edge) !== null, true);
});

Deno.test("les doublons ne comptent pas dans la limite de 30 aliments", () => {
  const foods = [...Array.from({ length: 30 }, (_, i) => `aliment ${i}`), "ALIMENT 0"];
  assertEquals(parseFoodPreferences({ ...VALID, refused_foods: foods })?.refusedFoods.length, 30);
});

Deno.test("normalisation : casse, accents et ligatures", () => {
  assertEquals(foldText("  Œuf  Brouillé "), "oeuf brouille");
  assertEquals(normalizedFoods(["Pâtes", "pates", "PÂTES", ""]), ["Pâtes"]);
});
