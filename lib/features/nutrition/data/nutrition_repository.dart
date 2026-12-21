import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/core/session/session.dart';
import 'package:flutter_app/features/nutrition/domain/meal.dart';
import 'package:flutter_app/features/nutrition/domain/nutrition_plan.dart';
import 'package:flutter_app/features/nutrition/domain/recipe.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

/// Repas du plan nutritionnel et recettes (API : `/meals`, `/recipes`).
class NutritionRepository {
  const new(this._api, this._base);

  final ApiClient _api;
  final String _base;

  /// Repas entre [from] et [to] inclus, avec leur recette, triés par jour puis par moment.
  Future<List<Meal>> fetchMeals({required DateTime from, required DateTime to}) async {
    final data = await _api.get(
      '$_base/meals',
      query: {'date_from': ApiDates.format(from), 'date_to': ApiDates.format(to)},
    );
    return [for (final j in jsonList(data)) Meal.fromJson(j)];
  }

  /// Plan actif, ou `null` s'il n'y en a pas.
  Future<NutritionPlan?> fetchActivePlan() async {
    final data = await _api.get('$_base/nutrition-plans/active');
    return data == null ? null : NutritionPlan.fromJson(Json.of(data));
  }

  /// Retour sur un repas : mangé, à moitié, pas mangé…
  Future<Meal> setMealStatus(String mealId, MealStatus status, {double? eatenRatio}) async =>
      Meal.fromJson(
        Json.of(
          await _api.patch('$_base/meals/$mealId', {
            'status': status.apiValue,
            'eaten_ratio': ?eatenRatio,
          }),
        ),
      );

  /// Déplace un repas prévu à [day]. 409 (message affichable) si un repas du même moment
  /// y est déjà prévu.
  Future<Meal> moveMeal(String mealId, DateTime day) async => Meal.fromJson(
    Json.of(await _api.patch('$_base/meals/$mealId', {'scheduled_on': ApiDates.format(day)})),
  );

  /// Lève une [ApiException] 404 si la recette n'existe pas.
  Future<Recipe> fetchRecipe(String id) async =>
      Recipe.fromJson(Json.of(await _api.get('$_base/recipes/$id')));
}

final nutritionRepositoryProvider = Provider<NutritionRepository>(
  (ref) => NutritionRepository(ref.watch(apiClientProvider), ref.watch(profilePathProvider)),
);

final activeNutritionPlanProvider = FutureProvider<NutritionPlan?>(
  (ref) => ref.watch(nutritionRepositoryProvider).fetchActivePlan(),
);

final FutureProviderFamily<Recipe, String> recipeProvider = FutureProvider.family(
  (ref, id) => ref.watch(nutritionRepositoryProvider).fetchRecipe(id),
);
