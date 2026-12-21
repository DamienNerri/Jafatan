import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/core/session/session.dart';
import 'package:flutter_app/features/nutrition/domain/food_deviation.dart';
import 'package:flutter_app/features/nutrition/domain/meal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Écarts alimentaires (API : `/food-deviations`).
class DeviationRepository {
  const new(this._api, this._base);

  final ApiClient _api;
  final String _base;

  /// Enregistre l'écart ; le coach IA estime calories et macros et propose un ajustement
  /// (5 à 15 s). Si l'IA échoue, l'écart est quand même enregistré, sans estimation.
  /// Avec [replacedMealId], le repas prévu passe en « remplacé ».
  Future<FoodDeviation> declare({
    required DateTime date,
    required DeviationCategory category,
    required String description,
    MealType? mealType,
    DeviationTrigger? trigger,
    bool isPlanned = false,
    String? replacedMealId,
  }) async => FoodDeviation.fromJson(
    Json.of(
      await _api.post('$_base/food-deviations', {
        'occurred_on': ApiDates.format(date),
        'category': category.apiValue,
        'description': description.trim(),
        'is_planned': isPlanned,
        'meal_type': ?mealType?.apiValue,
        'trigger': ?trigger?.apiValue,
        'meal_id': ?replacedMealId,
      }),
    ),
  );

  /// Écarts entre [from] et [to] inclus.
  Future<List<FoodDeviation>> fetch({required DateTime from, required DateTime to}) async {
    final data = await _api.get(
      '$_base/food-deviations',
      query: {'date_from': ApiDates.format(from), 'date_to': ApiDates.format(to)},
    );
    return [for (final j in jsonList(data)) FoodDeviation.fromJson(j)];
  }

  Future<void> delete(String id) => _api.delete('$_base/food-deviations/$id');
}

final deviationRepositoryProvider = Provider<DeviationRepository>(
  (ref) => DeviationRepository(ref.watch(apiClientProvider), ref.watch(profilePathProvider)),
);
