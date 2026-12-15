import { assertEquals, assertInstanceOf, assertRejects, assertStringIncludes } from "./assert.ts";
import {
  AIInvalidJSONError,
  AIPersonalDataError,
  AIProviderFactory,
  AIUnavailableError,
  generateJSON,
  GenerateJSONDeps,
  JSON_REMINDER,
  JSONSchema,
  RETRY_DELAY_MS,
} from "./index.ts";
import {
  FakeProvider,
  fakeProvider,
  rateLimited,
  serverError,
  Step,
  unauthorized,
} from "./testing.ts";

const schema: JSONSchema = {
  type: "object",
  required: ["repas", "calories"],
  properties: {
    repas: { type: "string", enum: ["petit-déjeuner", "déjeuner", "dîner"] },
    calories: { type: "integer" },
  },
};
const valid = JSON.stringify({ repas: "déjeuner", calories: 550 });

interface Setup {
  deps: GenerateJSONDeps;
  mistral: FakeProvider;
  gemini: FakeProvider;
  sleeps: number[];
  createdWithKeys: { mistral: string[]; gemini: string[] };
}

function setup(
  env: Record<string, string>,
  mistralSteps: Step[],
  geminiSteps: Step[] = [],
  forbidden: string[] = [],
): Setup {
  const mistral = fakeProvider("mistral", mistralSteps);
  const gemini = fakeProvider("gemini", geminiSteps);
  const sleeps: number[] = [];
  const createdWithKeys = { mistral: [] as string[], gemini: [] as string[] };
  const mistralFactory: AIProviderFactory = (key) => {
    createdWithKeys.mistral.push(key);
    return mistral;
  };
  const geminiFactory: AIProviderFactory = (key) => {
    createdWithKeys.gemini.push(key);
    return gemini;
  };
  return {
    deps: {
      env: (name) => env[name],
      providers: { mistral: mistralFactory, gemini: geminiFactory },
      sleep: (ms) => {
        sleeps.push(ms);
        return Promise.resolve();
      },
      forbidden,
    },
    mistral,
    gemini,
    sleeps,
    createdWithKeys,
  };
}

const MISTRAL_ONLY = { MISTRAL_API_KEY: "cle-mistral-test" };
const WITH_GEMINI = { MISTRAL_API_KEY: "cle-mistral-test", GEMINI_API_KEY: "cle-gemini-test" };

// --- Sans GEMINI_API_KEY ---------------------------------------------------

Deno.test("sans Gemini : succès Mistral du premier coup", async () => {
  const s = setup(MISTRAL_ONLY, [valid]);
  const result = await generateJSON(
    "Propose un déjeuner à 550 kcal.",
    schema,
    s.deps,
  );
  assertEquals(result, { repas: "déjeuner", calories: 550 });
  assertEquals(s.mistral.prompts.length, 1);
  assertEquals(s.createdWithKeys.gemini, []);
  assertEquals(s.sleeps, []);
});

Deno.test("sans Gemini : erreur Mistral (5xx) → nouvelle tentative après délai puis succès", async () => {
  const s = setup(MISTRAL_ONLY, [serverError(), valid]);
  const result = await generateJSON("Propose un repas.", schema, s.deps);
  assertEquals(result, { repas: "déjeuner", calories: 550 });
  assertEquals(s.mistral.prompts.length, 2);
  assertEquals(s.sleeps, [RETRY_DELAY_MS]);
});

Deno.test("sans Gemini : erreur 429 → nouvelle tentative", async () => {
  const s = setup(MISTRAL_ONLY, [rateLimited(), valid]);
  await generateJSON("Propose un repas.", schema, s.deps);
  assertEquals(s.mistral.prompts.length, 2);
});

Deno.test("sans Gemini : double erreur Mistral → AIUnavailableError, Gemini jamais appelé", async () => {
  const s = setup(MISTRAL_ONLY, [serverError(), serverError()]);
  const error = await assertRejects(
    () => generateJSON("Propose un repas.", schema, s.deps),
    AIUnavailableError,
  );
  assertStringIncludes(error.message, "indisponible");
  assertEquals(s.mistral.prompts.length, 2);
  assertEquals(s.gemini.prompts.length, 0);
  assertEquals(s.createdWithKeys.gemini, []);
});

Deno.test("sans Gemini : erreur non réessayable (401) → pas de nouvelle tentative", async () => {
  const s = setup(MISTRAL_ONLY, [unauthorized()]);
  await assertRejects(
    () => generateJSON("Propose un repas.", schema, s.deps),
    AIUnavailableError,
  );
  assertEquals(s.mistral.prompts.length, 1);
  assertEquals(s.sleeps, []);
});

Deno.test("GEMINI_API_KEY vide ou en espaces : traitée comme absente", async () => {
  const s = setup({ ...MISTRAL_ONLY, GEMINI_API_KEY: "   " }, [serverError(), serverError()]);
  await assertRejects(
    () => generateJSON("Propose un repas.", schema, s.deps),
    AIUnavailableError,
  );
  assertEquals(s.createdWithKeys.gemini, []);
});

// --- Avec GEMINI_API_KEY ---------------------------------------------------

Deno.test("avec Gemini : Mistral en erreur ×2 → bascule vers Gemini", async () => {
  const s = setup(WITH_GEMINI, [serverError(), serverError()], [valid]);
  const result = await generateJSON("Propose un repas.", schema, s.deps);
  assertEquals(result, { repas: "déjeuner", calories: 550 });
  assertEquals(s.mistral.prompts.length, 2);
  assertEquals(s.gemini.prompts.length, 1);
  assertEquals(s.createdWithKeys.gemini, ["cle-gemini-test"]);
});

Deno.test("avec Gemini : Mistral OK → Gemini jamais appelé", async () => {
  const s = setup(WITH_GEMINI, [valid], [valid]);
  await generateJSON("Propose un repas.", schema, s.deps);
  assertEquals(s.gemini.prompts.length, 0);
});

Deno.test("avec Gemini : tout le monde en erreur → AIUnavailableError avec les causes", async () => {
  const s = setup(
    WITH_GEMINI,
    [serverError(), serverError()],
    [serverError("gemini"), serverError("gemini")],
  );
  const error = await assertRejects(
    () => generateJSON("Propose un repas.", schema, s.deps),
    AIUnavailableError,
  );
  assertEquals(error.causes.length, 2);
});

// --- JSON invalide ---------------------------------------------------------

const invalidCases: [string, string][] = [
  ["non parsable", "voici ton repas : {"],
  ["champ requis manquant", JSON.stringify({ repas: "dîner" })],
  ["mauvais type", JSON.stringify({ repas: "dîner", calories: "550" })],
  ["enum hors liste", JSON.stringify({ repas: "goûter", calories: 200 })],
];

for (const [label, raw] of invalidCases) {
  Deno.test(`JSON invalide (${label}) → redemandé une fois puis accepté`, async () => {
    const s = setup(MISTRAL_ONLY, [raw, valid]);
    const result = await generateJSON("Propose un repas.", schema, s.deps);
    assertEquals(result, { repas: "déjeuner", calories: 550 });
    assertEquals(s.mistral.prompts, ["Propose un repas.", "Propose un repas." + JSON_REMINDER]);
  });

  Deno.test(`JSON invalide (${label}) deux fois → AIInvalidJSONError`, async () => {
    const s = setup(WITH_GEMINI, [raw, raw], [valid]);
    await assertRejects(
      () => generateJSON("Propose un repas.", schema, s.deps),
      AIInvalidJSONError,
    );
    assertEquals(s.mistral.prompts.length, 2);
    assertEquals(s.gemini.prompts.length, 0);
  });
}

// --- Données personnelles --------------------------------------------------

Deno.test("prompt avec un e-mail → rejet, aucun fournisseur appelé", async () => {
  const s = setup(WITH_GEMINI, [valid], [valid]);
  const error = await assertRejects(
    () => generateJSON("Utilisateur : jean.dupont@exemple.fr, 80 kg.", schema, s.deps),
    AIPersonalDataError,
  );
  assertEquals(error.message.includes("jean.dupont"), false);
  assertEquals(s.mistral.prompts.length, 0);
  assertEquals(s.gemini.prompts.length, 0);
  assertEquals(s.createdWithKeys.mistral, []);
});

Deno.test("prompt avec un nom interdit (casse et accents ignorés) → rejet, aucun appel", async () => {
  const s = setup(MISTRAL_ONLY, [valid], [], ["Hélène", "Dupont"]);
  const error = await assertRejects(
    () => generateJSON("Menu pour helene, 65 kg.", schema, s.deps),
    AIPersonalDataError,
  );
  assertEquals(error.message.includes("Hélène"), false);
  assertEquals(s.mistral.prompts.length, 0);
});

Deno.test("prompt sans donnée personnelle → envoyé tel quel", async () => {
  const s = setup(MISTRAL_ONLY, [valid], [], ["Hélène", "Dupont"]);
  await generateJSON("Femme, 34 ans, 65 kg, objectif 2000 kcal.", schema, s.deps);
  assertEquals(s.mistral.prompts, ["Femme, 34 ans, 65 kg, objectif 2000 kcal."]);
});

// --- Configuration ---------------------------------------------------------

Deno.test("sans MISTRAL_API_KEY → AIUnavailableError claire, aucun fournisseur créé", async () => {
  const s = setup({}, [valid]);
  const error = await assertRejects(
    () => generateJSON("Propose un repas.", schema, s.deps),
    AIUnavailableError,
  );
  assertStringIncludes(error.message, "MISTRAL_API_KEY");
  assertEquals(s.createdWithKeys.mistral, []);
});

Deno.test("MISTRAL_API_KEY vide → traitée comme absente", async () => {
  const s = setup({ MISTRAL_API_KEY: "  ", GEMINI_API_KEY: "cle-gemini-test" }, [valid], [valid]);
  await assertRejects(
    () => generateJSON("Propose un repas.", schema, s.deps),
    AIUnavailableError,
  );
  assertEquals(s.gemini.prompts.length, 0);
});

Deno.test("les clés n'apparaissent dans aucun message d'erreur", async () => {
  const s = setup(
    WITH_GEMINI,
    [serverError(), serverError()],
    [serverError("gemini"), serverError("gemini")],
  );
  const error = await assertRejects(
    () => generateJSON("Propose un repas.", schema, s.deps),
    AIUnavailableError,
  );
  const messages = [error.message, ...error.causes.map((c) => c.message)].join("\n");
  assertEquals(messages.includes("cle-mistral-test"), false);
  assertEquals(messages.includes("cle-gemini-test"), false);
  assertInstanceOf(error.causes[0], Error);
});
