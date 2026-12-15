import {
  AIProvider,
  AIProviderError,
  CompleteOptions,
  FetchLike,
  systemInstruction,
} from "./types.ts";

export const MISTRAL_URL = "https://api.mistral.ai/v1/chat/completions";
export const MISTRAL_DEFAULT_MODEL = "mistral-small-latest";

export interface MistralOptions {
  apiKey: string;
  model?: string;
  fetch?: FetchLike;
}

/** Fournisseur Mistral (offre gratuite), réponse forcée en JSON. */
export function createMistralProvider(options: MistralOptions): AIProvider {
  const doFetch: FetchLike = options.fetch ?? ((u, i) => fetch(u, i));
  const model = options.model ?? MISTRAL_DEFAULT_MODEL;
  const name = "mistral";

  return {
    name,
    async complete(prompt: string, opts: CompleteOptions): Promise<string> {
      let response: Response;
      try {
        response = await doFetch(MISTRAL_URL, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "Authorization": `Bearer ${options.apiKey}`,
          },
          body: JSON.stringify({
            model,
            temperature: 0.2,
            response_format: { type: "json_object" },
            messages: [
              { role: "system", content: systemInstruction(opts.schema) },
              { role: "user", content: prompt },
            ],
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
      const content = (data as any)?.choices?.[0]?.message?.content;
      if (typeof content !== "string" || content.length === 0) {
        throw new AIProviderError(name, response.status, true, "réponse vide.");
      }
      return content;
    },
  };
}
