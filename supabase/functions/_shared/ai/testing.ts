// Outils de test partagés : faux fournisseurs et faux `fetch` (aucun appel réseau).
import { AIProvider, AIProviderError, CompleteOptions } from "./types.ts";

/** Une étape scriptée : texte renvoyé ou erreur levée. */
export type Step = string | Error;

export interface FakeProvider extends AIProvider {
  readonly prompts: string[];
}

export function fakeProvider(name: string, steps: Step[]): FakeProvider {
  const prompts: string[] = [];
  let i = 0;
  return {
    name,
    prompts,
    complete(prompt: string, _opts: CompleteOptions): Promise<string> {
      prompts.push(prompt);
      const step = steps[i++];
      if (step === undefined) {
        return Promise.reject(new Error(`${name} : appel inattendu n°${i}`));
      }
      return step instanceof Error ? Promise.reject(step) : Promise.resolve(step);
    },
  };
}

export const serverError = (provider = "mistral") => AIProviderError.fromStatus(provider, 503);
export const rateLimited = (provider = "mistral") => AIProviderError.fromStatus(provider, 429);
export const unauthorized = (provider = "mistral") => AIProviderError.fromStatus(provider, 401);

export interface RecordedRequest {
  url: string;
  init: RequestInit;
}

/** Faux `fetch` : enregistre les requêtes et renvoie les réponses fournies. */
export function fakeFetch(responses: (Response | Error)[]) {
  const requests: RecordedRequest[] = [];
  let i = 0;
  const fn = (url: string, init: RequestInit = {}): Promise<Response> => {
    requests.push({ url, init });
    const r = responses[i++];
    if (r === undefined) return Promise.reject(new Error("requête inattendue"));
    return r instanceof Error ? Promise.reject(r) : Promise.resolve(r);
  };
  return { fetch: fn, requests };
}

export function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
