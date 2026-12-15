/**
 * Interface IA unique côté serveur : `generateJSON(prompt, schema)`.
 *
 * - Fournisseur principal : Mistral (`MISTRAL_API_KEY`, obligatoire).
 * - Secours optionnel : Gemini, activé seulement si `GEMINI_API_KEY` est non vide.
 * - Erreur réseau, 429 ou 5xx : une nouvelle tentative après un délai, puis bascule
 *   vers le secours s'il existe, sinon `AIUnavailableError`.
 * - JSON non conforme au schéma : redemandé une fois, puis `AIInvalidJSONError`.
 * - Aucun e-mail ni nom interdit dans le prompt (`AIPersonalDataError`), vérifié
 *   avant tout appel.
 *
 * L'IA propose, le code calcule : aucun calcul nutritionnel ici.
 */
import { createGeminiProvider } from "./gemini.ts";
import { createMistralProvider } from "./mistral.ts";
import { assertNoPersonalData } from "./sanitize.ts";
import {
  AIInvalidJSONError,
  AIProvider,
  AIProviderError,
  AIProviderFactory,
  AIUnavailableError,
  JSONSchema,
} from "./types.ts";
import { validate } from "./validate.ts";

export * from "./types.ts";
export { validate } from "./validate.ts";
export { assertNoPersonalData } from "./sanitize.ts";

/** Délai avant la nouvelle tentative auprès d'un fournisseur en erreur. */
export const RETRY_DELAY_MS = 1000;

export const JSON_REMINDER =
  "\n\nRéponds uniquement avec un JSON valide conforme au schéma, sans aucun texte autour.";

export interface GenerateJSONDeps {
  /** Lecture des variables d'environnement (par défaut `Deno.env.get`). */
  env?: (name: string) => string | undefined;
  /** Fabriques des fournisseurs (par défaut les vrais clients HTTP). */
  providers?: {
    mistral?: AIProviderFactory;
    gemini?: AIProviderFactory;
  };
  /** Attente entre deux tentatives (injectable pour les tests). */
  sleep?: (ms: number) => Promise<void>;
  /** Chaînes interdites dans le prompt (ex. prénom et nom du profil). */
  forbidden?: readonly string[];
}

export async function generateJSON<T = unknown>(
  prompt: string,
  schema: JSONSchema,
  deps: GenerateJSONDeps = {},
): Promise<T> {
  assertNoPersonalData(prompt, deps.forbidden ?? []);

  const env = deps.env ?? ((name: string) => Deno.env.get(name));
  const sleep = deps.sleep ??
    ((ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms)));
  const mistralFactory = deps.providers?.mistral ??
    ((apiKey: string) => createMistralProvider({ apiKey }));
  const geminiFactory = deps.providers?.gemini ??
    ((apiKey: string) => createGeminiProvider({ apiKey }));

  const mistralKey = env("MISTRAL_API_KEY")?.trim() ?? "";
  if (mistralKey === "") {
    throw new AIUnavailableError(
      "Le service IA n'est pas configuré : la variable d'environnement MISTRAL_API_KEY est absente.",
    );
  }
  const chain: AIProvider[] = [mistralFactory(mistralKey)];
  const geminiKey = env("GEMINI_API_KEY")?.trim() ?? "";
  if (geminiKey !== "") {
    chain.push(geminiFactory(geminiKey));
  }

  const failures: Error[] = [];
  for (const provider of chain) {
    try {
      return await askProvider<T>(provider, prompt, schema, sleep);
    } catch (error) {
      if (error instanceof AIProviderError) {
        failures.push(error);
        continue; // bascule vers le fournisseur suivant s'il existe
      }
      throw error;
    }
  }
  throw new AIUnavailableError(
    "Le service IA est momentanément indisponible. Réessaie dans quelques instants.",
    failures,
  );
}

/** Interroge un fournisseur, redemande une fois si le JSON est invalide. */
async function askProvider<T>(
  provider: AIProvider,
  prompt: string,
  schema: JSONSchema,
  sleep: (ms: number) => Promise<void>,
): Promise<T> {
  const first = parseAndValidate(
    await completeWithRetry(provider, prompt, schema, sleep),
    schema,
  );
  if (first.ok) return first.value as T;

  const second = parseAndValidate(
    await completeWithRetry(provider, prompt + JSON_REMINDER, schema, sleep),
    schema,
  );
  if (second.ok) return second.value as T;

  throw new AIInvalidJSONError(provider.name, second.problems);
}

/** Un appel, puis une seule nouvelle tentative après un délai si l'erreur s'y prête. */
async function completeWithRetry(
  provider: AIProvider,
  prompt: string,
  schema: JSONSchema,
  sleep: (ms: number) => Promise<void>,
): Promise<string> {
  try {
    return await provider.complete(prompt, { schema });
  } catch (error) {
    if (!(error instanceof AIProviderError) || !error.retryable) throw error;
    await sleep(RETRY_DELAY_MS);
    return await provider.complete(prompt, { schema });
  }
}

type Parsed =
  | { ok: true; value: unknown }
  | { ok: false; problems: string[] };

function parseAndValidate(raw: string, schema: JSONSchema): Parsed {
  let value: unknown;
  try {
    value = JSON.parse(raw);
  } catch {
    return { ok: false, problems: ["réponse non parsable en JSON"] };
  }
  const problems = validate(value, schema);
  return problems.length === 0 ? { ok: true, value } : { ok: false, problems };
}
