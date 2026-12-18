// Mêmes cas que Packages/JafatanCore/Tests/JafatanCoreTests/NutritionCalculatorTests.swift.
import { assertEquals, assertThrows } from "../ai/assert.ts";
import {
  ActivityLevel,
  adjustment,
  basalMetabolicRate,
  BodyProfile,
  BodyProfileError,
  dailyCalorieFloor,
  GOALS,
  makeBodyProfile,
  minimumCalories,
  PACES,
  proteinReferenceWeightKg,
  Sex,
  SEXES,
  swiftRound,
  targetCalories,
  targets,
  totalDailyEnergyExpenditure,
} from "./targets.ts";

function profile(
  o: { weight?: number; height?: number; age?: number; sex?: Sex; activity?: ActivityLevel } = {},
): BodyProfile {
  return makeBodyProfile({
    weightKg: o.weight ?? 80,
    heightCm: o.height ?? 180,
    ageYears: o.age ?? 30,
    sex: o.sex ?? "male",
    activity: o.activity ?? "moderate",
  });
}

function assertClose(actual: number, expected: number, accuracy = 0.001) {
  if (Math.abs(actual - expected) > accuracy) {
    throw new Error(`${actual} ≠ ${expected} (± ${accuracy})`);
  }
}

Deno.test("métabolisme de base homme : 1780", () => {
  assertClose(basalMetabolicRate(profile()), 1780);
});

Deno.test("métabolisme de base femme : 1320,25", () => {
  assertClose(basalMetabolicRate(profile({ weight: 60, height: 165, sex: "female" })), 1320.25);
});

Deno.test("dépense quotidienne = métabolisme × facteur d'activité", () => {
  assertClose(totalDailyEnergyExpenditure(profile({ activity: "moderate" })), 1780 * 1.55);
});

Deno.test("perte de poids : déficit appliqué", () => {
  const p = profile();
  assertClose(targetCalories(p, "loseWeight", "moderate"), totalDailyEnergyExpenditure(p) * 0.85);
});

Deno.test("prise de masse : surplus appliqué", () => {
  const p = profile();
  assertClose(targetCalories(p, "gainMass", "moderate"), totalDailyEnergyExpenditure(p) * 1.10);
});

Deno.test("perte : vitesse rapide = moins de calories", () => {
  const p = profile();
  const slow = targetCalories(p, "loseWeight", "slow");
  const fast = targetCalories(p, "loseWeight", "fast");
  assertEquals(fast < slow, true);
});

Deno.test("plancher du sexe jamais franchi (petite femme âgée sédentaire) : 1200", () => {
  const p = profile({ weight: 50, height: 155, age: 60, sex: "female", activity: "sedentary" });
  assertClose(targetCalories(p, "loseWeight", "fast"), 1200);
});

Deno.test("perte : jamais sous le plancher du sexe", () => {
  for (const sex of SEXES) {
    for (const pace of PACES) {
      const p = profile({ weight: 120, height: 190, age: 25, sex, activity: "sedentary" });
      const t = targetCalories(p, "loseWeight", pace);
      assertEquals(t >= minimumCalories(sex), true);
      assertEquals(t >= dailyCalorieFloor(p, "loseWeight"), true);
    }
  }
});

Deno.test("planchers inchangés : 1500 homme, 1200 femme", () => {
  assertEquals(minimumCalories("male"), 1500);
  assertEquals(minimumCalories("female"), 1200);
});

Deno.test("déficit et surplus restent modérés (mêmes valeurs que JafatanCore)", () => {
  assertEquals(PACES.map((p) => adjustment("loseWeight", p)), [-0.10, -0.15, -0.20]);
  assertEquals(PACES.map((p) => adjustment("gainMass", p)), [0.05, 0.10, 0.15]);
});

Deno.test("plancher journalier : plancher du sexe, quel que soit l'objectif", () => {
  const p = profile();
  assertEquals(dailyCalorieFloor(p, "loseWeight"), 1500);
  assertEquals(dailyCalorieFloor(p, "gainMass"), 1500);
  const f = profile({ weight: 50, height: 155, age: 60, sex: "female", activity: "sedentary" });
  assertEquals(dailyCalorieFloor(f, "loseWeight"), 1200);
});

Deno.test("macros : la somme retombe sur les calories (± 10)", () => {
  for (const goal of GOALS) {
    const t = targets(profile(), goal, "moderate");
    const fromMacros = t.proteinG * 4 + t.carbsG * 4 + t.fatG * 9;
    assertClose(fromMacros, t.calories, 10);
  }
});

Deno.test("protéines selon l'objectif : 160 g en perte, 144 g en prise de masse", () => {
  const p = profile({ weight: 80 });
  assertEquals(targets(p, "loseWeight", "slow").proteinG, 160);
  assertEquals(targets(p, "gainMass", "slow").proteinG, 144);
});

Deno.test("le métabolisme de base n'est plus un plancher", () => {
  const p = profile({ weight: 110, height: 180, age: 30, activity: "sedentary" });
  assertClose(targetCalories(p, "loseWeight", "fast"), 1996.8);
});

Deno.test("protéines : poids plafonné à un IMC de 25 (162 g et non 220 g)", () => {
  const p = profile({ weight: 110, height: 180, age: 30, activity: "light" });
  assertClose(proteinReferenceWeightKg(p), 81);
  assertEquals(targets(p, "loseWeight", "fast"), {
    calories: 2288,
    proteinG: 162,
    carbsG: 266,
    fatG: 64,
  });
  assertEquals(proteinReferenceWeightKg(profile()), 80);
});

Deno.test("cibles complètes d'un cas de référence (homme 80 kg, modéré, perte modérée)", () => {
  // TDEE = 1780 × 1,55 = 2759 ; × 0,85 = 2345,15 → 2345 kcal ; P = 160 ; L = 65 ; G = 280.
  assertEquals(targets(profile(), "loseWeight", "moderate"), {
    calories: 2345,
    proteinG: 160,
    carbsG: 280,
    fatG: 65,
  });
});

Deno.test("arrondi identique à Swift : la moitié s'éloigne de zéro", () => {
  assertEquals(swiftRound(2.5), 3);
  assertEquals(swiftRound(2.4999), 2);
  assertEquals(swiftRound(-2.5), -3);
  assertEquals(swiftRound(-0.4), 0);
});

Deno.test("refuse les mineurs", () => {
  const e = assertThrows(() => profile({ age: 17 }), BodyProfileError);
  assertEquals(e.reason, "ageOutOfRange");
});

Deno.test("refuse les valeurs absurdes", () => {
  assertThrows(() => profile({ weight: 10 }), BodyProfileError);
  assertThrows(() => profile({ height: 300 }), BodyProfileError);
  assertThrows(() => profile({ age: 30.5 }), BodyProfileError);
  assertThrows(() => profile({ weight: Number.NaN }), BodyProfileError);
});
