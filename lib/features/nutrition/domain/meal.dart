import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/core/date/day_time.dart';
import 'package:flutter_app/features/nutrition/domain/recipe.dart';

/// Moments de repas, dans l'ordre de la journée. [usualTime] place le repas dans le planning
/// (l'API ne donne pas d'heure).
enum MealType {
  breakfast('breakfast', 'Petit-déjeuner', DayTime(7, 30)),
  morningSnack('morning_snack', 'Collation du matin', DayTime(10, 30)),
  lunch('lunch', 'Déjeuner', DayTime(12, 30)),
  afternoonSnack('afternoon_snack', 'Goûter', DayTime(16, 30)),
  dinner('dinner', 'Dîner', DayTime(20)),
  eveningSnack('evening_snack', 'Collation du soir', DayTime(21, 30));

  new(this.apiValue, this.label, this.usualTime);

  final String apiValue;
  final String label;
  final DayTime usualTime;

  static MealType parse(String value) =>
      values.firstWhere((t) => t.apiValue == value, orElse: () => lunch);
}

enum MealStatus {
  planned('planned'),
  eaten('eaten'),
  partiallyEaten('partially_eaten'),
  replaced('replaced'),
  skipped('skipped');

  new(this.apiValue);

  final String apiValue;

  static MealStatus parse(String value) =>
      values.firstWhere((s) => s.apiValue == value, orElse: () => planned);
}

/// Un repas daté du plan nutritionnel, avec sa recette complète.
///
/// [servings] = nombre de parts à manger. Les quantités de la recette sont pour
/// `recipe.servings` parts : utiliser [grams] pour les adapter à ce repas.
class Meal {
  const new({
    required this.id,
    required this.date,
    required this.type,
    required this.servings,
    required this.recipe,
    this.status = MealStatus.planned,
  });

  factory fromJson(Json j) => Meal(
    id: j.string('id'),
    date: j.date('scheduled_on'),
    type: MealType.parse(j.string('meal_type')),
    servings: j.number('servings'),
    status: MealStatus.parse(j.string('status')),
    recipe: Recipe.fromJson(j.object('recipe')),
  );

  final String id;
  final DateTime date;
  final MealType type;
  final double servings;
  final MealStatus status;
  final Recipe recipe;

  /// Part de la recette mangée à ce repas (1,5 parts d'une recette pour 2 = 0,75).
  double get _factor => servings / recipe.servings;

  int get calories => (recipe.caloriesPerServing * servings).round();
  double? get proteinG => _scale(recipe.proteinGPerServing);
  double? get carbsG => _scale(recipe.carbsGPerServing);
  double? get fatG => _scale(recipe.fatGPerServing);

  /// Quantité de [ingredient] pour ce repas.
  double grams(Ingredient ingredient) => ingredient.quantityG * _factor;

  double? _scale(double? perServing) => perServing == null ? null : perServing * servings;
}
