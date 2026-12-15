/**
 * Types communs de l'interface IA côté serveur.
 *
 * Seul point d'entrée pour le reste du code : `generateJSON` dans `index.ts`.
 * Les clés API ne sont jamais incluses dans les messages d'erreur.
 */

/** Sous-ensemble de JSON Schema pris en charge par `validate.ts`. */
export interface JSONSchema {
  type?:
    | "object"
    | "array"
    | "string"
    | "number"
    | "integer"
    | "boolean"
    | "null";
  properties?: Record<string, JSONSchema>;
  required?: readonly string[];
  items?: JSONSchema;
  enum?: readonly (string | number | boolean | null)[];
}

export interface CompleteOptions {
  /** Schéma attendu, rappelé au modèle dans l'instruction système. */
  schema: JSONSchema;
}

/** Un fournisseur d'IA : renvoie le texte brut (censé être du JSON). */
export interface AIProvider {
  readonly name: string;
  complete(prompt: string, opts: CompleteOptions): Promise<string>;
}

/** Fabrique un fournisseur à partir de sa clé API. */
export type AIProviderFactory = (apiKey: string) => AIProvider;

/** Signature minimale de `fetch`, injectable dans les tests. */
export type FetchLike = (
  input: string,
  init?: RequestInit,
) => Promise<Response>;

/** Erreur d'un fournisseur (réseau, quota, erreur serveur, réponse vide…). */
export class AIProviderError extends Error {
  constructor(
    readonly provider: string,
    readonly status: number | undefined,
    /** Vrai pour une erreur réseau, un 429 ou un 5xx : ça vaut le coup de réessayer. */
    readonly retryable: boolean,
    detail: string,
  ) {
    super(`Le fournisseur IA « ${provider} » a échoué : ${detail}`);
    this.name = "AIProviderError";
  }

  static fromStatus(provider: string, status: number): AIProviderError {
    const retryable = status === 429 || status >= 500;
    return new AIProviderError(
      provider,
      status,
      retryable,
      `réponse HTTP ${status}.`,
    );
  }
}

/** Le JSON reçu est invalide, même après une nouvelle demande. */
export class AIInvalidJSONError extends Error {
  constructor(readonly provider: string, readonly problems: readonly string[]) {
    super(
      `La réponse de l'IA (« ${provider} ») n'est pas un JSON conforme au schéma : ${
        problems.join(" ; ")
      }`,
    );
    this.name = "AIInvalidJSONError";
  }
}

/** Aucun fournisseur n'est configuré ou disponible. */
export class AIUnavailableError extends Error {
  constructor(message: string, readonly causes: readonly Error[] = []) {
    super(message);
    this.name = "AIUnavailableError";
  }
}

/** Le prompt contient une donnée personnelle (e-mail, nom…) : refusé avant tout appel. */
export class AIPersonalDataError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "AIPersonalDataError";
  }
}

/** Instruction système commune : JSON uniquement, conforme au schéma. */
export function systemInstruction(schema: JSONSchema): string {
  return "Tu réponds uniquement avec un objet JSON valide, sans texte autour, " +
    `conforme à ce schéma JSON : ${JSON.stringify(schema)}`;
}
