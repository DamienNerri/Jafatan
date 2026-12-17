import { assertEquals, assertStringIncludes } from "../_shared/ai/assert.ts";
import { generateJSON } from "../_shared/ai/index.ts";
import { FakeProvider, fakeProvider, serverError, Step } from "../_shared/ai/testing.ts";
import { addDays } from "../_shared/nutrition/weekly-review.ts";
import {
  DOCTOR_ADVICE,
  INSUFFICIENT_DATA_MESSAGE,
  WEEKLY_REVIEW_PROMPT_VERSION,
} from "../_shared/prompts/weekly-review.v1.ts";
import {
  ApplyWeeklyReviewArgs,
  handleWeeklyReview,
  ReviewProfileRecord,
  ReviewRecord,
  WeeklyReviewDeps,
  WeighInRecord,
} from "./handler.ts";

const CALLER = "11111111-1111-1111-1111-111111111111";
const EMAIL = "jean.dupont@exemple.fr";
// Faux JWT dont la charge utile contient l'e-mail (comme un vrai jeton Supabase).
const VALID_JWT = `entete.${btoa(JSON.stringify({ sub: CALLER, email: EMAIL }))}.signature`;
const TODAY = "2026-12-17";
const NOW = new Date("2026-12-17T10:00:00Z");
const AI_MESSAGE =
  "Belle semaine ! Tu avances un peu plus vite que prévu, alors on te donne un peu plus d'énergie. Continue comme ça !";

function profileRow(extra: Partial<ReviewProfileRecord> = {}): ReviewProfileRecord {
  return {
    weight_kg: "80.00",
    height_cm: "180.0",
    age_years: 30,
    sex: "male",
    activity: "moderate",
    goal: "loseWeight",
    pace: "moderate",
    calorie_adjustment_kcal: 0,
    ...extra,
  };
}

/** 6 pesées : 3 la semaine d'avant (`previous`), 3 cette semaine (`current`). */
function weighIns(previous: number, current: number): WeighInRecord[] {
  return [13, 10, 8, 6, 3, 0].map((d) => ({
    measured_on: addDays(TODAY, -d),
    weight_kg: String(d >= 7 ? previous : current),
  }));
}

interface Setup {
  deps: WeeklyReviewDeps;
  provider: FakeProvider;
  applied: ApplyWeeklyReviewArgs[];
}

function setup(
  steps: Step[],
  o: {
    profile?: ReviewProfileRecord | null;
    reviews?: ReviewRecord[];
    weighIns?: WeighInRecord[];
    applyFails?: { code?: string };
  } = {},
): Setup {
  const provider = fakeProvider("mistral", steps);
  const applied: ApplyWeeklyReviewArgs[] = [];
  return {
    provider,
    applied,
    deps: {
      getUserId: (jwt) => Promise.resolve(jwt === VALID_JWT ? CALLER : null),
      loadProfile: (jwt, userId) => {
        assertEquals(jwt, VALID_JWT);
        assertEquals(userId, CALLER);
        return Promise.resolve(o.profile === undefined ? profileRow() : o.profile);
      },
      loadRecentReviews: (jwt, limit) => {
        assertEquals(jwt, VALID_JWT);
        assertEquals(limit, 2);
        return Promise.resolve(o.reviews ?? []);
      },
      loadWeighIns: (jwt, from, to) => {
        assertEquals(jwt, VALID_JWT);
        assertEquals([from, to], ["2026-12-04", TODAY]);
        return Promise.resolve(o.weighIns ?? weighIns(81, 79.9));
      },
      // Le vrai `generateJSON` (interface IA unique), branché sur un faux fournisseur.
      generate: (prompt, schema) =>
        generateJSON(prompt, schema, {
          env: (name) => (name === "MISTRAL_API_KEY" ? "cle-test" : undefined),
          providers: { mistral: () => provider },
          sleep: () => Promise.resolve(),
          forbidden: [],
        }),
      applyReview: (args) => {
        if (o.applyFails) return Promise.reject(o.applyFails);
        applied.push(args);
        return Promise.resolve(1);
      },
      now: () => NOW,
    },
  };
}

function request(
  init: { method?: string; auth?: string | null; body?: unknown; rawBody?: string } = {},
): Request {
  const headers = new Headers({ "Content-Type": "application/json" });
  if (init.auth !== null) headers.set("Authorization", init.auth ?? `Bearer ${VALID_JWT}`);
  const method = init.method ?? "POST";
  return new Request("http://localhost/functions/v1/weekly-review", {
    method,
    headers,
    body: method === "GET"
      ? undefined
      : init.rawBody ?? JSON.stringify(init.body ?? { today: TODAY }),
  });
}

const aiReply = (message = AI_MESSAGE) => JSON.stringify({ message });

// --- Cas nominal ---------------------------------------------------------------------------

Deno.test("perte trop rapide : +100 kcal calculés en code, message de l'IA, bilan enregistré", async () => {
  const s = setup([aiReply()]);
  const res = await handleWeeklyReview(request(), s.deps);
  assertEquals(res.status, 200);
  assertEquals(await res.json(), {
    decision: "tooFast",
    reviewed_on: TODAY,
    trend_kg: 79.9,
    change_kg: -1.1,
    delta_kcal: 100,
    adjustment_kcal: 100,
    calories_kcal: 2444,
    message: AI_MESSAGE,
    prompt_version: WEEKLY_REVIEW_PROMPT_VERSION,
  });
  assertEquals(s.applied, [{
    p_user_id: CALLER,
    p_reviewed_on: TODAY,
    p_goal: "loseWeight",
    p_trend_kg: 79.9,
    p_previous_trend_kg: 81,
    p_change_kg: -1.1,
    p_decision: "tooFast",
    p_delta_kcal: 100,
    p_adjustment_after_kcal: 100,
    p_calories_kcal: 2444,
    p_new_weight_kg: 79.9,
    p_message: AI_MESSAGE,
  }]);
});

Deno.test("prompt : uniquement des chiffres et la décision, ni nom ni e-mail ni identifiant", async () => {
  const s = setup([aiReply()]);
  await handleWeeklyReview(request(), s.deps);
  assertEquals(s.provider.prompts.length, 1);
  const prompt = s.provider.prompts[0];
  assertStringIncludes(prompt, "perte de poids");
  assertStringIncludes(prompt, "−1,1 kg en une semaine");
  assertStringIncludes(prompt, "+100 kcal par jour");
  assertStringIncludes(prompt, "N'écris AUCUN chiffre");
  for (const forbidden of [EMAIL, CALLER, "jean", VALID_JWT]) {
    assertEquals(prompt.includes(forbidden), false, forbidden);
  }
});

Deno.test("prise trop rapide : −100 kcal", async () => {
  const s = setup([aiReply()], {
    profile: profileRow({ goal: "gainMass" }),
    weighIns: weighIns(80, 80.5),
  });
  const res = await handleWeeklyReview(request(), s.deps);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals([body.decision, body.delta_kcal, body.calories_kcal], ["tooFast", -100, 2943]);
});

Deno.test("stagnation sur 3 bilans : −100 kcal en perte", async () => {
  const s = setup([aiReply()], {
    weighIns: weighIns(80, 80.05),
    reviews: [
      { reviewed_on: "2026-12-10", goal: "loseWeight", change_kg: "0.05", decision: "none" },
      { reviewed_on: "2026-12-03", goal: "loseWeight", change_kg: "-0.05", decision: "none" },
    ],
  });
  const res = await handleWeeklyReview(request(), s.deps);
  const body = await res.json();
  assertEquals([body.decision, body.delta_kcal], ["stagnation", -100]);
  assertEquals(s.applied[0].p_adjustment_after_kcal, -100);
});

Deno.test("ajustement existant pris en compte et borné", async () => {
  const s = setup([aiReply()], { profile: profileRow({ calorie_adjustment_kcal: "300" }) });
  const res = await handleWeeklyReview(request(), s.deps);
  const body = await res.json();
  assertEquals([body.decision, body.delta_kcal, body.adjustment_kcal], ["tooFast", 0, 300]);
});

// --- Message ---------------------------------------------------------------------------------

Deno.test("IA en panne : texte de secours fixe, bilan quand même enregistré", async () => {
  const s = setup([serverError(), serverError()]);
  const res = await handleWeeklyReview(request(), s.deps);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertStringIncludes(body.message, "on remonte un peu tes calories");
  assertEquals(s.applied.length, 1);
  assertEquals(s.applied[0].p_message, body.message);
});

Deno.test("message de l'IA avec des chiffres : refusé, texte de secours", async () => {
  const s = setup([aiReply("Tu as perdu 1,1 kg, on ajoute 100 kcal par jour : bravo à toi !")]);
  const body = await (await handleWeeklyReview(request(), s.deps)).json();
  assertEquals(/[0-9]/.test(body.message), false);
  assertStringIncludes(body.message, "on remonte un peu tes calories");
});

Deno.test("perte trop rapide 2 bilans de suite : conseil médical ajouté en code", async () => {
  const s = setup([aiReply()], {
    reviews: [{
      reviewed_on: "2026-12-10",
      goal: "loseWeight",
      change_kg: -1,
      decision: "tooFast",
    }],
  });
  const body = await (await handleWeeklyReview(request(), s.deps)).json();
  assertEquals(body.message, `${AI_MESSAGE} ${DOCTOR_ADVICE}`);
  assertStringIncludes(body.message, "médecin");
});

Deno.test("perte trop rapide, calories déjà au maximum : inchangées, conseil médical dès le 1er bilan", async () => {
  const s = setup([aiReply()], { profile: profileRow({ calorie_adjustment_kcal: 300 }) });
  const res = await handleWeeklyReview(request(), s.deps);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.decision, "tooFast");
  assertEquals(body.delta_kcal, 0);
  assertEquals(body.adjustment_kcal, 300);
  assertEquals(body.message, `${AI_MESSAGE} ${DOCTOR_ADVICE}`);
  assertEquals(body.message.endsWith(DOCTOR_ADVICE), true);
  assertStringIncludes(s.provider.prompts[0] ?? "", "ne peuvent plus remonter");
});

Deno.test("pas de conseil médical après un seul bilan trop rapide", async () => {
  const s = setup([aiReply()]);
  const body = await (await handleWeeklyReview(request(), s.deps)).json();
  assertEquals(body.message.includes("médecin"), false);
});

// --- Refus -----------------------------------------------------------------------------------

Deno.test("données insuffisantes : message fixe, sans IA ni enregistrement", async () => {
  const s = setup([], { weighIns: weighIns(80, 80).slice(3) });
  const res = await handleWeeklyReview(request(), s.deps);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.decision, "insufficientData");
  assertEquals(body.reviewed_on, null);
  assertEquals(body.delta_kcal, 0);
  assertEquals(body.message, INSUFFICIENT_DATA_MESSAGE);
  assertEquals(s.provider.prompts.length, 0);
  assertEquals(s.applied.length, 0);
});

Deno.test("dernier bilan il y a moins de 7 jours : 409 sans appel à l'IA", async () => {
  const s = setup([], {
    reviews: [{ reviewed_on: "2026-12-11", goal: "loseWeight", change_kg: 0, decision: "none" }],
  });
  const res = await handleWeeklyReview(request(), s.deps);
  assertEquals(res.status, 409);
  const body = await res.json();
  assertEquals(body.code, "review_too_soon");
  assertEquals(body.next_review_on, "2026-12-18");
  assertEquals(s.provider.prompts.length, 0);
  assertEquals(s.applied.length, 0);
});

Deno.test("bilan 7 jours après le précédent : accepté", async () => {
  const s = setup([aiReply()], {
    reviews: [{ reviewed_on: "2026-12-10", goal: "loseWeight", change_kg: 0, decision: "none" }],
  });
  assertEquals((await handleWeeklyReview(request(), s.deps)).status, 200);
});

Deno.test("la base refuse (bilan concurrent) : 409", async () => {
  const s = setup([aiReply()], { applyFails: { code: "55000" } });
  const res = await handleWeeklyReview(request(), s.deps);
  assertEquals(res.status, 409);
  assertEquals((await res.json()).code, "review_too_soon");
});

Deno.test("échec d'enregistrement inattendu : 500", async () => {
  const s = setup([aiReply()], { applyFails: { code: "XX000" } });
  const res = await handleWeeklyReview(request(), s.deps);
  assertEquals(res.status, 500);
});

Deno.test("méthode autre que POST : 405", async () => {
  const s = setup([]);
  const res = await handleWeeklyReview(request({ method: "GET" }), s.deps);
  assertEquals(res.status, 405);
  assertEquals(res.headers.get("Allow"), "POST");
});

Deno.test("sans jeton ou jeton invalide : 401", async () => {
  const s = setup([]);
  assertEquals((await handleWeeklyReview(request({ auth: null }), s.deps)).status, 401);
  assertEquals((await handleWeeklyReview(request({ auth: "Bearer faux" }), s.deps)).status, 401);
});

Deno.test("date absente, invalide ou trop éloignée de celle du serveur : 400", async () => {
  const s = setup([]);
  for (const body of [{}, { today: "2026-02-30" }, { today: "2026-12-25" }, { today: 3 }]) {
    assertEquals((await handleWeeklyReview(request({ body }), s.deps)).status, 400);
  }
  assertEquals((await handleWeeklyReview(request({ rawBody: "pas du json" }), s.deps)).status, 400);
  assertEquals(s.applied.length, 0);
});

Deno.test("profil absent ou invalide : 422 sans appel à l'IA", async () => {
  const missing = setup([], { profile: null });
  const res = await handleWeeklyReview(request(), missing.deps);
  assertEquals(res.status, 422);
  assertEquals((await res.json()).code, "profile_missing");
  const invalid = setup([], { profile: profileRow({ goal: "maintain" }) });
  const res2 = await handleWeeklyReview(request(), invalid.deps);
  assertEquals((await res2.json()).code, "profile_invalid");
  assertEquals(invalid.provider.prompts.length, 0);
});
