// Format JSON d'un plan de repas produit par l'IA (réutilisable par JAF-21).
//
// Sortie compacte pour l'offre gratuite : les recettes sont listées une fois (`recipes`) et
// référencées par leur clé dans les jours (`days`) ; une recette peut revenir (batch cooking).
// Unité : grammes uniquement (la table `foods` n'a encore ni poids unitaire ni densité).
// Les bornes fines (quantités, durées, dates…) sont contrôlées en code par `check.ts`.

import type { JSONSchema } from "../ai/types.ts";

export const MEAL_TYPES = ["breakfast", "lunch", "dinner", "snack"] as const;
export type MealType = typeof MEAL_TYPES[number];

export interface PlanIngredient {
  food_id: number;
  quantity: number;
  unit: "g";
}

export interface PlanStep {
  text: string;
  timer_seconds?: number;
}

export interface PlanRecipe {
  key: string;
  title: string;
  servings: number;
  duration_minutes: number;
  ingredients: PlanIngredient[];
  steps: PlanStep[];
}

export interface PlanMeal {
  meal_type: MealType;
  recipe_key: string;
  servings: number;
}

export interface PlanDay {
  date: string;
  meals: PlanMeal[];
}

export interface MealPlanDraft {
  recipes: PlanRecipe[];
  days: PlanDay[];
}

export const MEAL_PLAN_SCHEMA: JSONSchema = {
  type: "object",
  required: ["recipes", "days"],
  properties: {
    recipes: {
      type: "array",
      items: {
        type: "object",
        required: ["key", "title", "servings", "duration_minutes", "ingredients", "steps"],
        properties: {
          key: { type: "string" },
          title: { type: "string" },
          servings: { type: "integer" },
          duration_minutes: { type: "integer" },
          ingredients: {
            type: "array",
            items: {
              type: "object",
              required: ["food_id", "quantity", "unit"],
              properties: {
                food_id: { type: "integer" },
                quantity: { type: "number" },
                unit: { type: "string", enum: ["g"] },
              },
            },
          },
          steps: {
            type: "array",
            items: {
              type: "object",
              required: ["text"],
              properties: {
                text: { type: "string" },
                timer_seconds: { type: "integer" },
              },
            },
          },
        },
      },
    },
    days: {
      type: "array",
      items: {
        type: "object",
        required: ["date", "meals"],
        properties: {
          date: { type: "string" },
          meals: {
            type: "array",
            items: {
              type: "object",
              required: ["meal_type", "recipe_key", "servings"],
              properties: {
                meal_type: { type: "string", enum: MEAL_TYPES },
                recipe_key: { type: "string" },
                servings: { type: "number" },
              },
            },
          },
        },
      },
    },
  },
};

/**
 * Copie normalisée : textes sans espaces autour, quantités et portions arrondies à 2 décimales
 * comme les colonnes `numeric(8,2)` et `numeric(4,2)` (la valeur contrôlée = la valeur enregistrée).
 */
export function normalizeDraft(draft: MealPlanDraft): MealPlanDraft {
  return {
    recipes: draft.recipes.map((r) => ({
      key: r.key.trim(),
      title: r.title.trim(),
      servings: r.servings,
      duration_minutes: r.duration_minutes,
      ingredients: r.ingredients.map((i) => ({
        food_id: i.food_id,
        quantity: round2(i.quantity),
        unit: i.unit,
      })),
      steps: r.steps.map((s) =>
        s.timer_seconds === undefined
          ? { text: s.text.trim() }
          : { text: s.text.trim(), timer_seconds: s.timer_seconds }
      ),
    })),
    days: draft.days.map((d) => ({
      date: d.date.trim(),
      meals: d.meals.map((m) => ({
        meal_type: m.meal_type,
        recipe_key: m.recipe_key.trim(),
        servings: round2(m.servings),
      })),
    })),
  };
}

export function round2(x: number): number {
  return Math.round(x * 100) / 100;
}
