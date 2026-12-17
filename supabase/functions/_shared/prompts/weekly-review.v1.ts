// Prompt versionné du message du bilan hebdomadaire (JAF-30, fiche Notion « Agent Bilan hebdo »).
//
// Toute modification du texte = nouvelle version (nouveau fichier `weekly-review.v2.ts`).
// Règles :
// - l'IA ne fait que FORMULER : décision, variation, ajustement et calories sont calculés en code
//   (`_shared/nutrition/weekly-review.ts`) et affichés à part par l'app ; le message ne contient
//   aucun chiffre (contrôlé en code, sinon texte de secours) ;
// - uniquement des chiffres et la décision dans le prompt : jamais de nom, d'e-mail, d'identifiant
//   ni de texte libre saisi par l'utilisateur ;
// - pas de conseil médical généré : la phrase « parles-en à un médecin » est ajoutée EN CODE ;
// - français, tutoiement, ton motivant, jamais culpabilisant.

import type { JSONSchema } from "../ai/types.ts";
import type { Goal } from "../nutrition/targets.ts";
import type { WeeklyReviewOutcome } from "../nutrition/weekly-review.ts";
import { GOAL_LABELS } from "./meal-plan.v1.ts";

export const WEEKLY_REVIEW_PROMPT_VERSION = "weekly-review.v1";

export const WEEKLY_REVIEW_SCHEMA: JSONSchema = {
  type: "object",
  properties: { message: { type: "string" } },
  required: ["message"],
};

/** Longueur acceptée du message de l'IA, en caractères. */
export const MESSAGE_LENGTH = { min: 20, max: 600 } as const;

/**
 * Phrase ajoutée en code quand la perte est trop rapide deux bilans de suite, ou trop rapide alors
 * que les calories ne peuvent plus remonter (`adviseDoctor`).
 */
export const DOCTOR_ADVICE =
  "Tu perds du poids plus vite que prévu : parles-en à un médecin pour avancer en toute sécurité.";

/** Message fixe quand les pesées manquent (aucun appel à l'IA). */
export const INSUFFICIENT_DATA_MESSAGE =
  "Pas encore assez de pesées pour faire ton bilan : pèse-toi au moins 4 fois sur deux semaines, dont une fois cette semaine, et on fait le point ensemble !";

export interface WeeklyReviewPromptInput {
  readonly goal: Goal;
  readonly outcome: WeeklyReviewOutcome;
}

/** Situation décrite à l'IA, choisie en code. */
export function situation(goal: Goal, o: WeeklyReviewOutcome): string {
  const loss = goal === "loseWeight";
  switch (o.decision) {
    case "tooFast":
      if (o.limitReached) {
        return loss
          ? "La perte est plus rapide que prévu, mais les calories sont déjà au maximum autorisé : elles ne peuvent plus remonter (le conseil de voir un médecin est ajouté par l'app, ne le répète pas)."
          : "La prise est plus rapide que prévu, mais les calories sont déjà au minimum autorisé : elles ne bougent pas.";
      }
      return loss
        ? "La perte est plus rapide que prévu : les calories sont remontées un peu pour protéger la santé et le muscle."
        : "La prise est plus rapide que prévu : les calories sont baissées un peu pour limiter la prise de gras.";
    case "stagnation":
      if (o.limitReached) {
        return "Le poids est stable depuis trois bilans, mais les calories sont déjà à leur limite de sécurité : elles ne bougent pas.";
      }
      return loss
        ? "Le poids est stable depuis trois bilans : les calories baissent un peu pour relancer la perte."
        : "Le poids est stable depuis trois bilans : les calories augmentent un peu pour relancer la prise.";
    case "none":
      if (o.wrongDirection) {
        return loss
          ? "Le poids a un peu remonté cette semaine : aucun changement de calories, on garde le cap."
          : "Le poids a un peu baissé cette semaine : aucun changement de calories, on garde le cap.";
      }
      return "L'évolution est dans le rythme prévu (ou stable depuis peu) : aucun changement de calories.";
    case "insufficientData":
      return "Pas assez de pesées pour faire le bilan.";
  }
}

export function buildWeeklyReviewPrompt(input: WeeklyReviewPromptInput): string {
  const { goal, outcome } = input;
  const change = outcome.changeKg ?? 0;
  const deltaText = outcome.deltaKcal === 0
    ? "aucun changement"
    : `${outcome.deltaKcal > 0 ? "+" : ""}${outcome.deltaKcal} kcal par jour`;
  return [
    "Tu es le coach de l'app Jafatan. Rédige le message du bilan hebdomadaire de l'utilisateur,",
    "en français, en le tutoyant, sur un ton chaleureux et motivant, jamais culpabilisant.",
    "",
    "Faits calculés par l'app (ne les modifie pas, ne les recalcule pas) :",
    `- Objectif : ${GOAL_LABELS[goal]}.`,
    `- Évolution de la moyenne du poids sur 7 jours : ${formatKg(change)} kg en une semaine.`,
    `- Rythme visé : environ ${formatKg(outcome.targetWeeklyChangeKg)} kg par semaine.`,
    `- Ajustement des calories décidé par l'app : ${deltaText}.`,
    `- Situation : ${situation(goal, outcome)}`,
    "",
    "Consignes :",
    "- 2 à 4 phrases courtes : ce qui se passe, ce qui change (ou pas), un encouragement concret.",
    "- N'écris AUCUN chiffre : l'app affiche déjà les nombres à côté de ton message.",
    "- Ne propose aucun autre changement de calories, de régime ni de sport.",
    "- Aucun conseil médical, aucun diagnostic.",
    "",
    'Réponds uniquement avec un JSON de la forme { "message": "…" }.',
  ].join("\n");
}

/** Message de l'IA accepté tel quel, ou `null` (texte de secours). */
export function acceptMessage(raw: unknown): string | null {
  if (typeof raw !== "object" || raw === null) return null;
  const message = (raw as { message?: unknown }).message;
  if (typeof message !== "string") return null;
  const text = message.trim().replace(/\s+/g, " ");
  if (text.length < MESSAGE_LENGTH.min || text.length > MESSAGE_LENGTH.max) return null;
  // Les chiffres viennent du code : un message qui en contient est refusé (l'IA ne doit pas en inventer).
  if (/[0-9]/.test(text) || text.includes("@")) return null;
  return text;
}

/** Texte de secours fixe, en code, quand l'IA échoue ou répond hors des règles. */
export function fallbackMessage(goal: Goal, o: WeeklyReviewOutcome): string {
  const loss = goal === "loseWeight";
  switch (o.decision) {
    case "tooFast":
      if (o.limitReached) {
        return loss
          ? "Tu avances plus vite que prévu ! Tes calories sont déjà au maximum prévu par l'app : on ne peut pas les changer. Prends soin de toi et avance en douceur."
          : "Ta prise est plus rapide que prévu, mais tes calories sont déjà au minimum prévu : on ne les change pas. Garde le rythme, tu construis du solide !";
      }
      return loss
        ? "Tu avances plus vite que prévu ! Pour protéger ta santé et ton muscle, on remonte un peu tes calories. Continue comme ça, en douceur."
        : "Ta prise est plus rapide que prévu : on baisse un peu tes calories pour construire du muscle de qualité. Garde le rythme !";
    case "stagnation":
      if (o.limitReached) {
        return "Ton poids est stable ces dernières semaines. Tes calories sont déjà à leur limite de sécurité : on ne les change pas. Bouge un peu plus au quotidien et garde confiance !";
      }
      return loss
        ? "Ton poids se stabilise depuis quelques semaines : on baisse un peu tes calories pour relancer la dynamique. Tu tiens le bon bout !"
        : "Ton poids se stabilise depuis quelques semaines : on augmente un peu tes calories pour relancer ta prise. Continue tes efforts !";
    case "none":
      if (o.wrongDirection) {
        return "Le poids fluctue d'une semaine à l'autre, c'est normal. On ne change rien à tes calories : garde le cap, chaque semaine compte !";
      }
      return "Tu es dans le bon rythme, bravo ! On ne change rien à tes calories : continue exactement comme ça.";
    case "insufficientData":
      return INSUFFICIENT_DATA_MESSAGE;
  }
}

/** Message final : texte de l'IA (ou de secours) + conseil médical ajouté en code si besoin. */
export function finalMessage(text: string, o: WeeklyReviewOutcome): string {
  return o.adviseDoctor ? `${text} ${DOCTOR_ADVICE}` : text;
}

function formatKg(value: number): string {
  const rounded = Math.round(Math.abs(value) * 10) / 10;
  const sign = value < 0 && rounded !== 0 ? "−" : value > 0 && rounded !== 0 ? "+" : "";
  return `${sign}${rounded.toString().replace(".", ",")}`;
}
