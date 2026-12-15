import { AIPersonalDataError } from "./types.ts";

const EMAIL_PATTERN = /[\p{L}\p{N}._%+-]+@[\p{L}\p{N}-]+(\.[\p{L}\p{N}-]+)*\.\p{L}{2,}/u;

/**
 * Refuse le prompt s'il contient une adresse e-mail ou l'une des chaînes
 * interdites (ex. prénom et nom du profil, fournis par l'appelant).
 * Comparaison insensible à la casse et aux accents.
 * Le message d'erreur ne recopie jamais la donnée trouvée.
 */
export function assertNoPersonalData(
  prompt: string,
  forbidden: readonly string[] = [],
): void {
  if (EMAIL_PATTERN.test(prompt)) {
    throw new AIPersonalDataError(
      "Le prompt contient une adresse e-mail : elle ne doit jamais être envoyée à l'IA.",
    );
  }
  const haystack = normalize(prompt);
  for (const entry of forbidden) {
    const needle = normalize(entry.trim());
    if (needle.length < 2) continue;
    if (haystack.includes(needle)) {
      throw new AIPersonalDataError(
        "Le prompt contient une donnée personnelle interdite (nom) : elle ne doit jamais être envoyée à l'IA.",
      );
    }
  }
}

function normalize(text: string): string {
  return text.normalize("NFD").replace(/\p{M}/gu, "").toLocaleLowerCase("fr");
}
