import { assertEquals, assertStringIncludes } from "../ai/assert.ts";
import { addDays, evaluateWeeklyReview, WeeklyReviewOutcome } from "../nutrition/weekly-review.ts";
import { makeBodyProfile } from "../nutrition/targets.ts";
import {
  acceptMessage,
  buildWeeklyReviewPrompt,
  DOCTOR_ADVICE,
  fallbackMessage,
  finalMessage,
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

function outcome(previous: number, current: number): WeeklyReviewOutcome {
  return evaluateWeeklyReview({
    body: BODY,
    goal: "loseWeight",
    pace: "moderate",
    adjustmentKcal: 0,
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
