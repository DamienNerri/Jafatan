import { assertEquals, assertRejects, assertStringIncludes } from "./assert.ts";
import { createGeminiProvider, GEMINI_BASE_URL, GEMINI_DEFAULT_MODEL } from "./gemini.ts";
import { createMistralProvider, MISTRAL_URL } from "./mistral.ts";
import { fakeFetch, jsonResponse } from "./testing.ts";
import { AIProviderError, JSONSchema } from "./types.ts";

const schema: JSONSchema = {
  type: "object",
  required: ["ok"],
  properties: { ok: { type: "boolean" } },
};
const KEY = "cle-secrete-test";

// --- Mistral ---------------------------------------------------------------

Deno.test("Mistral : requête au bon format, JSON demandé, clé dans l'en-tête", async () => {
  const f = fakeFetch([jsonResponse({ choices: [{ message: { content: '{"ok":true}' } }] })]);
  const provider = createMistralProvider({ apiKey: KEY, fetch: f.fetch });
  const text = await provider.complete("Bonjour", { schema });

  assertEquals(text, '{"ok":true}');
  assertEquals(f.requests.length, 1);
  const { url, init } = f.requests[0];
  assertEquals(url, MISTRAL_URL);
  assertEquals(init.method, "POST");
  const headers = new Headers(init.headers);
  assertEquals(headers.get("Authorization"), `Bearer ${KEY}`);
  const body = JSON.parse(init.body as string);
  assertEquals(body.response_format, { type: "json_object" });
  assertEquals(body.messages[0].role, "system");
  assertStringIncludes(body.messages[0].content, JSON.stringify(schema));
  assertEquals(body.messages[1], { role: "user", content: "Bonjour" });
  assertEquals(url.includes(KEY), false);
  assertEquals((init.body as string).includes(KEY), false);
});

Deno.test("Mistral : 503 → AIProviderError réessayable, sans la clé dans le message", async () => {
  const f = fakeFetch([jsonResponse({ message: "busy" }, 503)]);
  const provider = createMistralProvider({ apiKey: KEY, fetch: f.fetch });
  const error = await assertRejects(() => provider.complete("x", { schema }), AIProviderError);
  assertEquals(error.status, 503);
  assertEquals(error.retryable, true);
  assertEquals(error.message.includes(KEY), false);
});

Deno.test("Mistral : 401 → non réessayable", async () => {
  const f = fakeFetch([jsonResponse({}, 401)]);
  const provider = createMistralProvider({ apiKey: KEY, fetch: f.fetch });
  const error = await assertRejects(() => provider.complete("x", { schema }), AIProviderError);
  assertEquals(error.retryable, false);
});

Deno.test("Mistral : erreur réseau → AIProviderError réessayable", async () => {
  const f = fakeFetch([new TypeError(`échec de connexion avec ${KEY}`)]);
  const provider = createMistralProvider({ apiKey: KEY, fetch: f.fetch });
  const error = await assertRejects(() => provider.complete("x", { schema }), AIProviderError);
  assertEquals(error.retryable, true);
  assertEquals(error.message.includes(KEY), false);
});

Deno.test("Mistral : réponse sans contenu → AIProviderError", async () => {
  const f = fakeFetch([jsonResponse({ choices: [] })]);
  const provider = createMistralProvider({ apiKey: KEY, fetch: f.fetch });
  await assertRejects(() => provider.complete("x", { schema }), AIProviderError);
});

// --- Gemini ----------------------------------------------------------------

Deno.test("Gemini : requête au bon format, JSON demandé, clé dans l'en-tête et pas dans l'URL", async () => {
  const f = fakeFetch([
    jsonResponse({ candidates: [{ content: { parts: [{ text: '{"ok":' }, { text: "true}" }] } }] }),
  ]);
  const provider = createGeminiProvider({ apiKey: KEY, fetch: f.fetch });
  const text = await provider.complete("Bonjour", { schema });

  assertEquals(text, '{"ok":true}');
  const { url, init } = f.requests[0];
  assertEquals(url, `${GEMINI_BASE_URL}/${GEMINI_DEFAULT_MODEL}:generateContent`);
  assertEquals(url.includes(KEY), false);
  assertEquals(new Headers(init.headers).get("x-goog-api-key"), KEY);
  const body = JSON.parse(init.body as string);
  assertEquals(body.generationConfig.responseMimeType, "application/json");
  assertStringIncludes(body.systemInstruction.parts[0].text, JSON.stringify(schema));
  assertEquals(body.contents, [{ role: "user", parts: [{ text: "Bonjour" }] }]);
  assertEquals((init.body as string).includes(KEY), false);
});

Deno.test("Gemini : 429 → AIProviderError réessayable", async () => {
  const f = fakeFetch([jsonResponse({}, 429)]);
  const provider = createGeminiProvider({ apiKey: KEY, fetch: f.fetch });
  const error = await assertRejects(() => provider.complete("x", { schema }), AIProviderError);
  assertEquals(error.retryable, true);
  assertEquals(error.provider, "gemini");
});

Deno.test("Gemini : réponse vide → AIProviderError", async () => {
  const f = fakeFetch([jsonResponse({ candidates: [] })]);
  const provider = createGeminiProvider({ apiKey: KEY, fetch: f.fetch });
  await assertRejects(() => provider.complete("x", { schema }), AIProviderError);
});
