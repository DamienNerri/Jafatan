import { assertEquals, assertStringIncludes } from "../ai/assert.ts";
import { addDays, evaluateWeeklyReview, WeeklyReviewOutcome } from "../nutrition/weekly-review.ts";
import { makeBodyProfile } from "../nutrition/targets.ts";
import {
  acceptMessage,
  buildWeeklyReviewPrompt,
  DOCTOR_ADVICE,
  fallbackMessage,
  finalMessage,
  situation,
  WEEKLY_REVIEW_PROMPT_VERSION,
} from "./weekly-review.v1.ts";

const TODAY = "2026-12-17";
const BODY = makeBodyProfile({
  weightKg: 80,
  heightCm: 180,
  ageYears: 30,
  sex: "male",
  activity: "moderate",
});

function outcome(
  previous: number,
  current: number,
  o: { goal?: "loseWeight" | "gainMass"; adjustmentKcal?: number } = {},
): WeeklyReviewOutcome {
  return evaluateWeeklyReview({
    body: BODY,
    goal: o.goal ?? "loseWeight",
    pace: "moderate",
    adjustmentKcal: o.adjustmentKcal ?? 0,
    weighIns: [13, 10, 8, 6, 3, 0].map((d) => ({
      day: addDays(TODAY, -d),
      weightKg: d >= 7 ? previous : current,
    })),
    today: TODAY,
    previousReviews: [],
  });
}

Deno.test("prompt versionné", () => {
  assertEquals(WEEKLY_REVIEW_PROMPT_VERSION, "weekly-review.v1");
});

Deno.test("prompt : faits calculés en code, consignes de ton, aucun chiffre demandé", () => {
  const p = buildWeeklyReviewPrompt({ goal: "loseWeight", outcome: outcome(81, 79.9) });
  assertStringIncludes(p, "Objectif : perte de poids.");
  assertStringIncludes(p, "−1,1 kg en une semaine");
  assertStringIncludes(p, "environ −0,4 kg par semaine");
  assertStringIncludes(p, "+100 kcal par jour");
  assertStringIncludes(p, "calories sont remontées");
  assertStringIncludes(p, "tutoyant");
  assertStringIncludes(p, "N'écris AUCUN chiffre");
  assertStringIncludes(p, "Aucun conseil médical");
});

Deno.test("prompt : mauvais sens, aucun changement", () => {
  const p = buildWeeklyReviewPrompt({ goal: "loseWeight", outcome: outcome(80, 80.6) });
  assertStringIncludes(p, "aucun changement");
  assertStringIncludes(p, "Le poids a un peu remonté");
});

Deno.test("message de l'IA : chiffres, e-mail, longueur ou format refusés", () => {
  assertEquals(
    acceptMessage({ message: "  Belle semaine,   continue comme ça !  " }),
    "Belle semaine, continue comme ça !",
  );
  assertEquals(acceptMessage({ message: "Tu as perdu 1 kg, bravo à toi !" }), null);
  assertEquals(acceptMessage({ message: "Écris-moi à coach@exemple.fr pour la suite" }), null);
  assertEquals(acceptMessage({ message: "Bravo" }), null);
  assertEquals(acceptMessage({ message: "a".repeat(601) }), null);
  assertEquals(acceptMessage({ texte: "Belle semaine, continue comme ça !" }), null);
  assertEquals(acceptMessage("Belle semaine, continue comme ça !"), null);
});

Deno.test("textes de secours : sans chiffre, tutoiement", () => {
  for (const o of [outcome(81, 79.9), outcome(80.4, 80), outcome(80, 80.6)]) {
    const text = fallbackMessage("loseWeight", o);
    assertEquals(/[0-9]/.test(text), false);
    assertEquals(/\b(tu|ton|tes)\b/i.test(text), true);
  }
});

Deno.test("conseil médical ajouté en code seulement si demandé", () => {
  const o = outcome(81, 79.9);
  assertEquals(finalMessage("Bravo !", o), "Bravo !");
  assertEquals(finalMessage("Bravo !", { ...o, adviseDoctor: true }), `Bravo ! ${DOCTOR_ADVICE}`);
});

Deno.test("trop rapide mais borne atteinte : le message ne dit pas que les calories ont changé", () => {
  const loss = outcome(81, 79.9, { adjustmentKcal: 300 });
  const gain = outcome(80, 80.5, { goal: "gainMass", adjustmentKcal: -300 });
  assertEquals([loss.decision, loss.limitReached, loss.deltaKcal], ["tooFast", true, 0]);
  assertEquals([gain.decision, gain.limitReached, gain.deltaKcal], ["tooFast", true, 0]);
  for (const [goal, o] of [["loseWeight", loss], ["gainMass", gain]] as const) {
    for (const text of [situation(goal, o), fallbackMessage(goal, o)]) {
      assertEquals(/(sont remontées|on remonte|sont baissées|on baisse)/.test(text), false, text);
      assertEquals(/[0-9]/.test(text), false, text);
    }
    assertStringIncludes(buildWeeklyReviewPrompt({ goal, outcome: o }), "aucun changement");
  }
  assertStringIncludes(situation("loseWeight", loss), "ne peuvent plus remonter");
  assertStringIncludes(situation("gainMass", gain), "ne bougent pas");
  assertEquals(/\b(tu|ton|tes)\b/i.test(fallbackMessage("loseWeight", loss)), true);
  assertEquals(/\b(tu|ton|tes)\b/i.test(fallbackMessage("gainMass", gain)), true);
});

Deno.test("trop rapide sans borne : textes inchangés", () => {
  const loss = outcome(81, 79.9);
  const gain = outcome(80, 80.5, { goal: "gainMass" });
  assertStringIncludes(situation("loseWeight", loss), "calories sont remontées");
  assertStringIncludes(fallbackMessage("loseWeight", loss), "on remonte un peu tes calories");
  assertStringIncludes(situation("gainMass", gain), "calories sont baissées");
  assertStringIncludes(fallbackMessage("gainMass", gain), "on baisse un peu tes calories");
});
