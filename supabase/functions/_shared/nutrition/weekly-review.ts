// Portage TypeScript de `WeeklyReview` (JafatanCore, JAF-30) : bilan hebdomadaire.
//
// Les calculs sont faits en code, jamais par l'IA (règle n°3 de CLAUDE.md). Ce fichier doit donner
// EXACTEMENT les mêmes nombres que `WeeklyReview.swift` : `weekly-review_test.ts` reprend les cas
// de `WeeklyReviewTests.swift`. Garde-fous : pas de ±100 kcal par bilan, cumul borné à ±300,
// plancher jamais franchi (`adjustedCalories`), vitesses maximales (`maxWeeklyChangeKg`).

import {
  adjustedCalories,
  BodyProfile,
  clampedAdjustment,
  Goal,
  makeBodyProfile,
  maxWeeklyChangeKg,
  Pace,
  swiftRound,
  targetWeeklyChangeKg,
} from "./targets.ts";

export const DECISIONS = ["tooFast", "stagnation", "none", "insufficientData"] as const;
export type WeeklyReviewDecision = typeof DECISIONS[number];

/** Un bilan au plus tous les 7 jours. */
export const MINIMUM_INTERVAL_DAYS = 7;
/** Largeur de chaque fenêtre de moyenne, en jours. */
export const WINDOW_DAYS = 7;
/** Nombre minimal de pesées sur les 14 derniers jours. */
export const MINIMUM_WEIGH_INS = 4;
/** En dessous de cette variation (valeur absolue, kg par semaine), le poids stagne. */
export const STAGNATION_THRESHOLD_KG = 0.1;
/** Nombre de bilans consécutifs en stagnation avant d'ajuster. */
export const STAGNATION_REVIEWS = 3;
/** « Trop rapide » au-delà de la vitesse visée × 1,5 (ou de la vitesse maximale si plus basse). */
export const TOO_FAST_FACTOR = 1.5;
/** Pas d'ajustement par bilan, en kcal. */
export const STEP_KCAL = 100;

/** Une pesée : jour `yyyy-MM-dd` et poids en kg. */
export interface DayWeight {
  readonly day: string;
  readonly weightKg: number;
}

/** Bilan déjà enregistré (`weekly_reviews`), du plus récent au plus ancien. */
export interface PastWeeklyReview {
  readonly goal: Goal;
  readonly changeKg: number | null;
  readonly decision: WeeklyReviewDecision;
}

export interface WeeklyReviewOutcome {
  readonly decision: WeeklyReviewDecision;
  readonly trendKg: number | null;
  readonly previousTrendKg: number | null;
  readonly changeKg: number | null;
  readonly targetWeeklyChangeKg: number;
  readonly tooFastThresholdKg: number;
  readonly deltaKcal: number;
  readonly adjustmentBeforeKcal: number;
  readonly adjustmentAfterKcal: number;
  readonly caloriesBeforeKcal: number;
  readonly caloriesAfterKcal: number;
  readonly newWeightKg: number | null;
  readonly limitReached: boolean;
  readonly wrongDirection: boolean;
  readonly adviseDoctor: boolean;
}

export interface WeeklyReviewInput {
  readonly body: BodyProfile;
  readonly goal: Goal;
  readonly pace: Pace;
  readonly adjustmentKcal: number;
  readonly weighIns: readonly DayWeight[];
  /** Jour du bilan, `yyyy-MM-dd`. */
  readonly today: string;
  readonly previousReviews: readonly PastWeeklyReview[];
}

/** Jour `yyyy-MM-dd` décalé de `days` jours (calendrier grégorien, sans fuseau). */
export function addDays(day: string, days: number): string {
  const t = Date.parse(`${day}T00:00:00Z`);
  return new Date(t + days * 86_400_000).toISOString().slice(0, 10);
}

/** Premier jour où un nouveau bilan est possible. */
export function nextReviewDay(last: string): string {
  return addDays(last, MINIMUM_INTERVAL_DAYS);
}

/** Un bilan est-il possible `today` ? Oui sans bilan précédent ou 7 jours après le dernier. */
export function canReview(lastReview: string | null, today: string): boolean {
  return lastReview === null || today >= nextReviewDay(lastReview);
}

/** Arrondi à 2 décimales (comme `WeighIn.rounded`). */
export function round2(value: number): number {
  return swiftRound(value * 100) / 100;
}

/** Une pesée par jour (la dernière de la liste gagne), triées par jour croissant. */
function merged(weighIns: readonly DayWeight[]): DayWeight[] {
  const byDay = new Map<string, DayWeight>();
  for (const w of weighIns) byDay.set(w.day, w);
  return [...byDay.values()].sort((a, b) => (a.day < b.day ? -1 : a.day > b.day ? 1 : 0));
}

function average(weighIns: readonly DayWeight[]): number {
  let sum = 0;
  for (const w of weighIns) sum += w.weightKg;
  return round2(sum / weighIns.length);
}

/** Moyennes des fenêtres se terminant `today` et `today − 7`, ou `null` si données insuffisantes. */
export function windowAverages(
  weighIns: readonly DayWeight[],
  today: string,
): { current: number; previous: number } | null {
  const log = merged(weighIns);
  const currentStart = addDays(today, -(WINDOW_DAYS - 1));
  const previousEnd = addDays(today, -WINDOW_DAYS);
  const previousStart = addDays(today, -(2 * WINDOW_DAYS - 1));
  const current = log.filter((w) => w.day >= currentStart && w.day <= today);
  const previous = log.filter((w) => w.day >= previousStart && w.day <= previousEnd);
  if (
    current.length + previous.length < MINIMUM_WEIGH_INS || current.length === 0 ||
    previous.length === 0
  ) {
    return null;
  }
  return { current: average(current), previous: average(previous) };
}

/** Seuil « trop rapide », en kg par semaine (valeur positive). */
export function tooFastThresholdKg(body: BodyProfile, goal: Goal, pace: Pace): number {
  const target = Math.abs(targetWeeklyChangeKg(body, goal, pace));
  return Math.min(maxWeeklyChangeKg(body, goal), target * TOO_FAST_FACTOR);
}

function isStagnant(changeKg: number | null): boolean {
  return changeKg !== null && Math.abs(changeKg) < STAGNATION_THRESHOLD_KG;
}

/**
 * Les 2 bilans précédents stagnaient (même objectif, sans ajustement de stagnation entre-temps).
 * Consécutifs en bilans, pas forcément en semaines : les bilans « données insuffisantes » ne sont
 * pas enregistrés, donc deux bilans enregistrés peuvent être espacés de plus de 7 jours.
 */
export function previousStagnation(previous: readonly PastWeeklyReview[], goal: Goal): boolean {
  const recent = previous.slice(0, STAGNATION_REVIEWS - 1);
  if (recent.length !== STAGNATION_REVIEWS - 1) return false;
  return recent.every((r) =>
    r.goal === goal && isStagnant(r.changeKg) && r.decision !== "stagnation"
  );
}

function roundedCalories(body: BodyProfile, goal: Goal, pace: Pace, adjustment: number): number {
  return swiftRound(adjustedCalories(body, goal, pace, adjustment));
}

/** Calcule le bilan (même algorithme que `WeeklyReview.evaluate`). */
export function evaluateWeeklyReview(input: WeeklyReviewInput): WeeklyReviewOutcome {
  const { body, goal, pace, today, previousReviews } = input;
  const before = clampedAdjustment(input.adjustmentKcal);

  const averages = windowAverages(input.weighIns, today);
  if (!averages) {
    const calories = roundedCalories(body, goal, pace, before);
    return {
      decision: "insufficientData",
      trendKg: null,
      previousTrendKg: null,
      changeKg: null,
      targetWeeklyChangeKg: targetWeeklyChangeKg(body, goal, pace),
      tooFastThresholdKg: tooFastThresholdKg(body, goal, pace),
      deltaKcal: 0,
      adjustmentBeforeKcal: before,
      adjustmentAfterKcal: before,
      caloriesBeforeKcal: calories,
      caloriesAfterKcal: calories,
      newWeightKg: null,
      limitReached: false,
      wrongDirection: false,
      adviseDoctor: false,
    };
  }

  // Le profil passe au poids de la tendance : BMR, plancher et vitesses restent justes.
  const newWeightKg = swiftRound(averages.current * 10) / 10;
  let reviewBody: BodyProfile;
  try {
    reviewBody = makeBodyProfile({ ...body, weightKg: newWeightKg });
  } catch {
    reviewBody = body;
  }

  const change = round2(averages.current - averages.previous);
  const threshold = tooFastThresholdKg(reviewBody, goal, pace);
  const towardGoal = goal === "loseWeight" ? change < 0 : change > 0;

  let decision: WeeklyReviewDecision;
  let step: number;
  if (towardGoal && Math.abs(change) > threshold) {
    decision = "tooFast";
    step = goal === "loseWeight" ? STEP_KCAL : -STEP_KCAL;
  } else if (isStagnant(change) && previousStagnation(previousReviews, goal)) {
    decision = "stagnation";
    step = goal === "loseWeight" ? -STEP_KCAL : STEP_KCAL;
  } else {
    decision = "none";
    step = 0;
  }

  const caloriesBefore = roundedCalories(reviewBody, goal, pace, before);
  let after = clampedAdjustment(before + step);
  let caloriesAfter = roundedCalories(reviewBody, goal, pace, after);
  let limitReached = false;
  if (step !== 0 && (after === before || caloriesAfter === caloriesBefore)) {
    // Plancher, plafond ou cumul maximal atteint : rien ne bouge.
    limitReached = true;
    after = before;
    caloriesAfter = caloriesBefore;
  }

  // Conseil médical (ajouté en code au message) : perte trop rapide alors que les calories ne
  // peuvent plus remonter, ou perte trop rapide deux bilans de suite.
  const previous = previousReviews[0];
  const previousTooFast = previous?.goal === "loseWeight" && previous?.decision === "tooFast";
  const adviseDoctor = goal === "loseWeight" && decision === "tooFast" &&
    (limitReached || previousTooFast);

  return {
    decision,
    trendKg: averages.current,
    previousTrendKg: averages.previous,
    changeKg: change,
    targetWeeklyChangeKg: targetWeeklyChangeKg(reviewBody, goal, pace),
    tooFastThresholdKg: threshold,
    deltaKcal: after - before,
    adjustmentBeforeKcal: before,
    adjustmentAfterKcal: after,
    caloriesBeforeKcal: caloriesBefore,
    caloriesAfterKcal: caloriesAfter,
    newWeightKg,
    limitReached,
    wrongDirection: !towardGoal && Math.abs(change) >= STAGNATION_THRESHOLD_KG,
    adviseDoctor,
  };
}
