import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/features/nutrition/domain/meal.dart';
import 'package:flutter_app/features/nutrition/domain/recipe.dart';
import 'package:flutter_app/features/nutrition/presentation/meal_text.dart';
import 'package:flutter_app/features/training/domain/workout_session.dart';
import 'package:flutter_app/features/training/presentation/exercise_text.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_backend.dart';

void main() {
  group('Meal', () {
    // 1,5 part d'une recette prévue pour 2 parts.
    final meal = Meal.fromJson(
      Json(mealJson(id: 'm1', day: DateTime(2026, 11, 10), type: 'lunch', servings: 1.5)),
    );

    test('décode le repas et sa recette', () {
      expect(meal.type, MealType.lunch);
      expect(meal.date, DateTime(2026, 11, 10));
      expect(meal.recipe.servings, 2);
      expect(meal.recipe.ingredients.first.aisle, GroceryAisle.meatFish);
      expect(meal.recipe.steps.map((s) => s.order), [1, 2]); // triées
    });

    test('adapte quantités et calories aux parts mangées', () {
      final chicken = meal.recipe.ingredients.first; // 300 g pour 2 parts
      expect(meal.grams(chicken), 225);
      expect(meal.calories, 780); // 520 × 1,5
      expect(meal.proteinG, 63);
    });

    test('rayon inconnu : « Autres »', () {
      expect(GroceryAisle.parse('rayon_du_futur'), GroceryAisle.other);
      expect(GroceryAisle.parse(null), GroceryAisle.other);
    });
  });

  group('MealText', () {
    test('grammes arrondis, kilos au-delà de 1 000 g', () {
      expect(MealText.grams(224.6), '225 g');
      expect(MealText.grams(2.3), '2,5 g');
      expect(MealText.grams(1250), '1,3 kg');
    });

    test('mesure ménagère seulement pour la recette entière', () {
      const egg = Ingredient(name: 'Œufs', quantityG: 120, householdMeasure: '2 œufs');
      expect(MealText.quantity(egg, 120, wholeRecipe: true), '120 g (2 œufs)');
      expect(MealText.quantity(egg, 60, wholeRecipe: false), '60 g');
    });
  });

  group('ExerciseText', () {
    final session = WorkoutSession.fromJson(
      Json(sessionJson(id: 's1', day: DateTime(2026, 11, 10))),
    );

    test('les exercices sont rangés par phase', () {
      expect(session.phase(ExercisePhase.warmup).single.name, 'Marche sur tapis');
      expect(session.phase(ExercisePhase.cooldown).single.name, 'Étirements');
    });

    test('séries × répétitions, charge et récupération', () {
      expect(
        ExerciseText.describe(session.phase(ExercisePhase.main).single),
        '3 × 10 · 10 kg · récup 1 min',
      );
      expect(ExerciseText.describe(session.phase(ExercisePhase.warmup).single), '5 min · 5,5 km/h');
    });

    test('distance par série', () {
      expect(
        ExerciseText.describe(const Exercise(name: 'Crawl', sets: 8, distanceM: 50)),
        '8 × 50 m',
      );
    });
  });
}
