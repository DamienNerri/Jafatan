import { assertEquals } from "../ai/assert.ts";
import { CatalogFood } from "./check.ts";
import { countsInDay, dayKcalAround, PlanMealRecord } from "./meals.ts";

const PATES: CatalogFood = {
  id: 9200,
  name: "Pâtes cuites",
  aisle: "grocery",
  kcalPer100g: 200,
  proteinGPer100g: 5,
  carbsGPer100g: 40,
  fatGPer100g: 1,
};
const FOODS = new Map([[PATES.id, PATES]]);

/** Repas de 200 g de pâtes (400 kcal la portion). */
function meal(id: number, status: string, date = "2026-12-21"): PlanMealRecord {
  return {
    id,
    date,
    meal_type: "lunch",
    servings: 1,
    status,
    recipe: {
      title: "Pâtes",
      servings: 1,
      recipe_ingredients: [{ food_id: PATES.id, quantity: 200, unit: "g" }],
    },
  };
}

Deno.test("countsInDay : un repas remplacé ou sauté ne compte pas dans le jour", () => {
  assertEquals(countsInDay("planned"), true);
  assertEquals(countsInDay("eaten"), true);
  assertEquals(countsInDay("replaced"), false);
  assertEquals(countsInDay("skipped"), false);
});

Deno.test("dayKcalAround : ignore les repas sautés, remplacés et des autres jours", () => {
  const target = meal(1, "planned");
  const meals = [
    target,
    meal(2, "eaten"),
    meal(3, "skipped"),
    meal(4, "replaced"),
    meal(5, "planned", "2026-12-22"),
  ];
  assertEquals(dayKcalAround(meals, target, FOODS), { replacedKcal: 400, otherDayKcal: 400 });
});
