// Mêmes cas que Packages/JafatanCore/Tests/JafatanCoreTests/WeeklyReviewTests.swift (JAF-30).
import { assertEquals } from "../ai/assert.ts";
import {
  ActivityLevel,
  adjustedCalories,
  adjustedTargets,
  BodyProfile,
  dailyCalorieFloor,
  Goal,
  GOALS,
  makeBodyProfile,
  maxWeeklyChangeKg,
  minimumCalories,
  Pace,
  PACES,
  Sex,
  targetCalories,
  targets,
  targetWeeklyChangeKg,
  totalDailyEnergyExpenditure,
} from "./targets.ts";
import {
  addDays,
  canReview,
  DayWeight,
  evaluateWeeklyReview,
  nextReviewDay,
  PastWeeklyReview,
  WeeklyReviewInput,
  windowAverages,
} from "./weekly-review.ts";

const TODAY = "2026-12-17";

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

function assertClose(actual: number | null, expected: number, accuracy = 0.001) {
  if (actual === null || Math.abs(actual - expected) > accuracy) {
    throw new Error(`${actual} ≠ ${expected} (± ${accuracy})`);
  }
}

/** 6 pesées : 3 dans les 7 jours précédents (`previous`), 3 dans les 7 derniers jours (`current`). */
function series(previous: number, current: number): DayWeight[] {
  return [13, 10, 8, 6, 3, 0].map((d) => ({
    day: addDays(TODAY, -d),
    weightKg: d >= 7 ? previous : current,
  }));
}

function stagnant(goal: Goal, changes: number[] = [0.05, -0.05]): PastWeeklyReview[] {
  return changes.map((changeKg) => ({ goal, changeKg, decision: "none" }));
}

function review(o: Partial<WeeklyReviewInput> = {}) {
  return evaluateWeeklyReview({
    body: o.body ?? profile(),
    goal: o.goal ?? "loseWeight",
    pace: o.pace ?? "moderate",
    adjustmentKcal: o.adjustmentKcal ?? 0,
    weighIns: o.weighIns ?? series(80.4, 80),
    today: o.today ?? TODAY,
    previousReviews: o.previousReviews ?? [],
  });
}

// --- Nouveaux garde-fous (NutritionCalculator) -----------------------------------------------

Deno.test("vitesse visée : (cible − dépense) × 7 / 7700", () => {
  // Perte modérée : (2759 × 0,85 − 2759) × 7 / 7700 = −0,37623 kg/semaine.
  assertClose(targetWeeklyChangeKg(profile(), "loseWeight", "moderate"), -0.376227, 0.00001);
  assertClose(targetWeeklyChangeKg(profile(), "gainMass", "moderate"), 0.250818, 0.00001);
});

Deno.test("vitesses maximales : 1 % du poids en perte, 0,5 % en prise", () => {
  assertClose(maxWeeklyChangeKg(profile(), "loseWeight"), 0.8);
  assertClose(maxWeeklyChangeKg(profile(), "gainMass"), 0.4);
});

Deno.test("garde-fous existants inchangés", () => {
  assertEquals(minimumCalories("male"), 1500);
  assertEquals(minimumCalories("female"), 1200);
  assertClose(targetCalories(profile(), "loseWeight", "moderate"), 2759 * 0.85);
});

Deno.test("ajustement nul : exactement les cibles actuelles", () => {
  const sizes = [profile(), profile({ weight: 50, height: 155, age: 60, sex: "female" })];
  for (const p of sizes) {
    for (const goal of GOALS) {
      for (const pace of PACES) {
        assertEquals(adjustedTargets(p, goal, pace, 0), targets(p, goal, pace));
      }
    }
  }
});

Deno.test("ajustement appliqué et borné à ±300", () => {
  assertEquals(adjustedTargets(profile(), "loseWeight", "moderate", 100).calories, 2445);
  assertEquals(adjustedTargets(profile(), "loseWeight", "moderate", -300).calories, 2045);
  assertEquals(adjustedTargets(profile(), "loseWeight", "moderate", -900).calories, 2045);
});

Deno.test("perte : jamais au-dessus de la dépense ; prise : jamais au-dessus de dépense × 1,15", () => {
  const tdee = totalDailyEnergyExpenditure(profile());
  assertClose(adjustedCalories(profile(), "loseWeight", "slow", 300), tdee);
  assertClose(adjustedCalories(profile(), "gainMass", "fast", 300), tdee * 1.15);
});

Deno.test("plancher jamais franchi, quel que soit l'ajustement", () => {
  const bodies = [
    profile(),
    profile({ weight: 50, height: 155, age: 60, sex: "female", activity: "sedentary" }),
    profile({ weight: 60, height: 165, sex: "female", activity: "sedentary" }),
  ];
  for (const p of bodies) {
    for (const goal of GOALS) {
      for (const pace of PACES) {
        for (let adj = -300; adj <= 300; adj += 100) {
          const kcal = adjustedCalories(p, goal, pace, adj);
          if (adj !== 0 && kcal < dailyCalorieFloor(p, goal)) {
            throw new Error(`sous le plancher : ${kcal} (${goal}, ${pace}, ${adj})`);
          }
        }
      }
    }
  }
  // Petit profil : −300 kcal ramenés au plancher (métabolisme de base 1320,25).
  const p = profile({ weight: 60, height: 165, sex: "female", activity: "sedentary" });
  assertClose(adjustedCalories(p, "loseWeight", "moderate", -300), 1320.25);
});

// --- Fenêtres et données minimales ------------------------------------------------------------

Deno.test("données insuffisantes : moins de 4 pesées ou une fenêtre vide", () => {
  assertEquals(windowAverages(series(80, 79).slice(3), TODAY), null);
  const onlyRecent = [0, 1, 2, 3, 4].map((d) => ({ day: addDays(TODAY, -d), weightKg: 80 }));
  assertEquals(windowAverages(onlyRecent, TODAY), null);
  const r = review({ weighIns: onlyRecent, adjustmentKcal: 100 });
  assertEquals(r.decision, "insufficientData");
  assertEquals(r.deltaKcal, 0);
  assertEquals(r.adjustmentAfterKcal, 100);
  assertEquals(r.newWeightKg, null);
});

Deno.test("pesées hors des 14 derniers jours ou dans le futur ignorées", () => {
  const weighIns = [
    ...series(81, 80),
    { day: addDays(TODAY, -20), weightKg: 120 },
    { day: addDays(TODAY, 1), weightKg: 40 },
  ];
  const averages = windowAverages(weighIns, TODAY);
  assertEquals(averages, { current: 80, previous: 81 });
});

Deno.test("bilan possible 7 jours après le précédent", () => {
  assertEquals(nextReviewDay("2026-12-10"), "2026-12-17");
  assertEquals(canReview(null, TODAY), true);
  assertEquals(canReview("2026-12-10", TODAY), true);
  assertEquals(canReview("2026-12-11", TODAY), false);
  assertEquals(addDays("2026-12-28", 7), "2027-01-04");
});

// --- Décisions ------------------------------------------------------------------------------

Deno.test("perte dans le rythme : aucun ajustement", () => {
  const r = review();
  assertEquals(r.decision, "none");
  assertEquals(r.deltaKcal, 0);
  assertClose(r.changeKg, -0.4);
  assertEquals(r.newWeightKg, 80);
  assertEquals(r.caloriesAfterKcal, 2345);
});

Deno.test("perte trop rapide : +100 kcal", () => {
  const r = review({ weighIns: series(81, 79.9) });
  assertEquals(r.decision, "tooFast");
  assertEquals(r.deltaKcal, 100);
  assertEquals(r.adjustmentAfterKcal, 100);
  assertClose(r.changeKg, -1.1);
  assertClose(r.tooFastThresholdKg, 0.564024, 0.00001);
  assertEquals(r.newWeightKg, 79.9);
  assertEquals(r.caloriesBeforeKcal, 2344);
  assertEquals(r.caloriesAfterKcal, 2444);
  assertEquals(r.adviseDoctor, false);
});

Deno.test("perte trop rapide 2 bilans de suite : conseil médical", () => {
  const r = review({
    weighIns: series(81, 79.9),
    previousReviews: [{ goal: "loseWeight", changeKg: -1, decision: "tooFast" }],
  });
  assertEquals(r.adviseDoctor, true);
});

Deno.test("perte trop rapide, calories déjà au maximum : rien ne bouge, conseil médical dès le 1er bilan", () => {
  const r = review({ adjustmentKcal: 300, weighIns: series(81, 79.9) });
  assertEquals(r.decision, "tooFast");
  assertEquals(r.deltaKcal, 0);
  assertEquals(r.adjustmentAfterKcal, 300);
  assertEquals(r.caloriesAfterKcal, r.caloriesBeforeKcal);
  assertEquals(r.limitReached, true);
  assertEquals(r.adviseDoctor, true);
});

Deno.test("prise trop rapide, calories déjà au minimum : rien ne bouge, pas de conseil médical", () => {
  const r = review({ goal: "gainMass", adjustmentKcal: -300, weighIns: series(80, 80.5) });
  assertEquals(r.decision, "tooFast");
  assertEquals(r.deltaKcal, 0);
  assertEquals(r.adjustmentAfterKcal, -300);
  assertEquals(r.limitReached, true);
  assertEquals(r.adviseDoctor, false);
});

Deno.test("prise trop rapide : −100 kcal", () => {
  const r = review({ goal: "gainMass", weighIns: series(80, 80.5) });
  assertEquals(r.decision, "tooFast");
  assertEquals(r.deltaKcal, -100);
  assertEquals(r.caloriesBeforeKcal, 3043);
  assertEquals(r.caloriesAfterKcal, 2943);
  assertEquals(r.adviseDoctor, false);
});

Deno.test("stagnation sur 3 bilans en perte : −100 kcal", () => {
  const r = review({ weighIns: series(80, 80.05), previousReviews: stagnant("loseWeight") });
  assertEquals(r.decision, "stagnation");
  assertEquals(r.deltaKcal, -100);
  assertEquals(r.newWeightKg, 80.1);
  assertEquals(r.caloriesBeforeKcal, 2346);
  assertEquals(r.caloriesAfterKcal, 2246);
});

Deno.test("stagnation sur 3 bilans en prise : +100 kcal", () => {
  const r = review({
    goal: "gainMass",
    weighIns: series(80, 80),
    previousReviews: stagnant("gainMass", [0, 0.09]),
  });
  assertEquals(r.decision, "stagnation");
  assertEquals(r.deltaKcal, 100);
  assertEquals(r.caloriesAfterKcal, 3135);
});

Deno.test("stagnation sur 2 bilans seulement : aucun ajustement", () => {
  const twoOnly = review({
    weighIns: series(80, 80.05),
    previousReviews: stagnant("loseWeight", [0.05]),
  });
  assertEquals(twoOnly.decision, "none");
  assertEquals(twoOnly.deltaKcal, 0);
  const broken = review({
    weighIns: series(80, 80.05),
    previousReviews: [...stagnant("loseWeight", [0.05]), {
      goal: "loseWeight",
      changeKg: -0.4,
      decision: "none",
    }],
  });
  assertEquals(broken.decision, "none");
  const otherGoal = review({ weighIns: series(80, 80.05), previousReviews: stagnant("gainMass") });
  assertEquals(otherGoal.decision, "none");
  const justAdjusted = review({
    weighIns: series(80, 80.05),
    previousReviews: [{ goal: "loseWeight", changeKg: 0, decision: "stagnation" }, {
      goal: "loseWeight",
      changeKg: 0,
      decision: "none",
    }],
  });
  assertEquals(justAdjusted.decision, "none");
});

Deno.test("mauvais sens : aucun ajustement, signalé pour le message", () => {
  const r = review({ weighIns: series(80, 80.6) });
  assertEquals(r.decision, "none");
  assertEquals(r.deltaKcal, 0);
  assertEquals(r.wrongDirection, true);
});

Deno.test("plancher atteint : aucun ajustement sous le plancher", () => {
  const small = profile({ weight: 50, height: 155, age: 60, sex: "female", activity: "sedentary" });
  const r = review({
    body: small,
    pace: "fast",
    adjustmentKcal: -200,
    weighIns: series(50, 50),
    previousReviews: stagnant("loseWeight", [0, 0]),
  });
  assertEquals(r.decision, "stagnation");
  assertEquals(r.deltaKcal, 0);
  assertEquals(r.adjustmentAfterKcal, -200);
  assertEquals(r.limitReached, true);
  assertEquals(r.caloriesAfterKcal, 1200);
});

Deno.test("pas maximal ±100 et cumul borné à ±300", () => {
  const atMax = review({
    goal: "gainMass",
    adjustmentKcal: 300,
    weighIns: series(80, 80),
    previousReviews: stagnant("gainMass", [0, 0]),
  });
  assertEquals(atMax.deltaKcal, 0);
  assertEquals(atMax.adjustmentAfterKcal, 300);
  assertEquals(atMax.limitReached, true);
  const outOfRange = review({ adjustmentKcal: 5000, weighIns: series(81, 79.9) });
  assertEquals(outOfRange.adjustmentBeforeKcal, 300);
  assertEquals(outOfRange.adjustmentAfterKcal, 300);
  // Pas toujours de 100 kcal au plus, quel que soit le cas.
  for (const r of [review({ weighIns: series(90, 70) }), atMax, outOfRange]) {
    if (Math.abs(r.deltaKcal) > 100) throw new Error(`pas trop grand : ${r.deltaKcal}`);
  }
});

Deno.test("chaque objectif et chaque allure donnent une décision valide", () => {
  for (const goal of GOALS) {
    for (const pace of PACES) {
      const r = review({ goal, pace: pace as Pace });
      if (!["tooFast", "stagnation", "none"].includes(r.decision)) throw new Error(r.decision);
    }
  }
});
