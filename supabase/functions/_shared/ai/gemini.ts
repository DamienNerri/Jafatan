import {
  AIProvider,
  AIProviderError,
  CompleteOptions,
  FetchLike,
  systemInstruction,
} from "./types.ts";

export const GEMINI_BASE_URL = "https://generativelanguage.googleapis.com/v1beta/models";
export const GEMINI_DEFAULT_MODEL = "gemini-2.0-flash";

export interface GeminiOptions {
  apiKey: string;
  model?: string;
  fetch?: FetchLike;
}

/**
 * Fournisseur Gemini (offre gratuite), utilisé en secours seulement.
 * La clé passe dans l'en-tête `x-goog-api-key`, jamais dans l'URL.
 */
export function createGeminiProvider(options: GeminiOptions): AIProvider {
  const doFetch: FetchLike = options.fetch ?? ((u, i) => fetch(u, i));
  const model = options.model ?? GEMINI_DEFAULT_MODEL;
  const name = "gemini";

  return {
    name,
    async complete(prompt: string, opts: CompleteOptions): Promise<string> {
      let response: Response;
      try {
        response = await doFetch(`${GEMINI_BASE_URL}/${model}:generateContent`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-goog-api-key": options.apiKey,
          },
          body: JSON.stringify({
            systemInstruction: {
              parts: [{ text: systemInstruction(opts.schema) }],
            },
            contents: [{ role: "user", parts: [{ text: prompt }] }],
            generationConfig: {
              temperature: 0.2,
              responseMimeType: "application/json",
            },
          }),
        });
      } catch {
        throw new AIProviderError(name, undefined, true, "erreur réseau.");
      }
      if (!response.ok) {
        await response.body?.cancel();
        throw AIProviderError.fromStatus(name, response.status);
      }
      let data: unknown;
      try {
        data = await response.json();
      } catch {
        throw new AIProviderError(name, response.status, true, "réponse illisible.");
      }
      // deno-lint-ignore no-explicit-any
      const parts = (data as any)?.candidates?.[0]?.content?.parts;
      const text = Array.isArray(parts)
        ? parts.map((p) => (typeof p?.text === "string" ? p.text : "")).join("")
        : "";
      if (text.length === 0) {
        throw new AIProviderError(name, response.status, true, "réponse vide.");
      }
      return text;
    },
  };
}
