import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/features/nutrition/domain/meal.dart';

/// Type d'écart. Un écart n'est jamais un échec : libellés neutres, pas de rouge.
enum DeviationCategory {
  fastFood('fast_food', 'Fast-food'),
  restaurant('restaurant', 'Restaurant'),
  alcohol('alcohol', 'Bar, alcool'),
  sweets('sweets', 'Sucré'),
  saltySnacks('salty_snacks', 'Apéro salé'),
  snacking('snacking', 'Grignotage'),
  extraPortion('extra_portion', 'Portion en plus'),
  other('other', 'Autre');

  new(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static DeviationCategory parse(String value) =>
      values.firstWhere((c) => c.apiValue == value, orElse: () => other);
}

/// Contexte de l'écart : aide le coach à anticiper, pas à juger.
enum DeviationTrigger {
  planned('planned', 'Repas libre prévu'),
  socialEvent('social_event', 'Sortie, soirée, repas de famille'),
  craving('craving', 'Envie'),
  hunger('hunger', 'Faim'),
  lackOfTime('lack_of_time', 'Pas le temps de cuisiner'),
  stress('stress', 'Stress'),
  fatigue('fatigue', 'Fatigue'),
  boredom('boredom', 'Ennui'),
  other('other', 'Autre');

  new(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static DeviationTrigger? parse(String? value) =>
      values.where((t) => t.apiValue == value).firstOrNull;
}

/// Un écart déclaré, avec l'estimation et le conseil du coach IA.
class FoodDeviation {
  const new({
    required this.id,
    required this.date,
    required this.category,
    required this.description,
    this.mealType,
    this.trigger,
    this.isPlanned = false,
    this.mealId,
    this.estimatedCalories,
    this.estimatedProteinG,
    this.estimatedCarbsG,
    this.estimatedFatG,
    this.aiAdjustment,
  });

  factory fromJson(Json j) => FoodDeviation(
    id: j.string('id'),
    date: j.date('occurred_on'),
    category: DeviationCategory.parse(j.string('category')),
    description: j.string('description'),
    mealType: switch (j.stringOrNull('meal_type')) {
      final t? => MealType.parse(t),
      null => null,
    },
    trigger: DeviationTrigger.parse(j.stringOrNull('trigger')),
    isPlanned: j.booleanOrNull('is_planned') ?? false,
    mealId: j.stringOrNull('meal_id'),
    estimatedCalories: j.integerOrNull('estimated_calories'),
    estimatedProteinG: j.numberOrNull('estimated_protein_g'),
    estimatedCarbsG: j.numberOrNull('estimated_carbs_g'),
    estimatedFatG: j.numberOrNull('estimated_fat_g'),
    aiAdjustment: j.stringOrNull('ai_adjustment'),
  );

  final String id;
  final DateTime date;
  final DeviationCategory category;

  /// Ce qui a été mangé, en clair : « Menu Whopper, frites, Coca ».
  final String description;
  final MealType? mealType;
  final DeviationTrigger? trigger;

  /// Repas libre prévu (compte dans les repas libres de la semaine).
  final bool isPlanned;

  /// Repas prévu remplacé par cet écart.
  final String? mealId;

  /// Estimations du coach (`null` si l'analyse IA a échoué : l'écart reste enregistré).
  final int? estimatedCalories;
  final double? estimatedProteinG;
  final double? estimatedCarbsG;
  final double? estimatedFatG;

  /// Conseil bienveillant pour la suite.
  final String? aiAdjustment;
}
