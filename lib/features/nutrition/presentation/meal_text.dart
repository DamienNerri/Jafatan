import 'package:flutter_app/core/format/french_format.dart';
import 'package:flutter_app/features/nutrition/domain/meal.dart';
import 'package:flutter_app/features/nutrition/domain/recipe.dart';
import 'package:material_ui/material_ui.dart';

/// Textes et icônes d'affichage des repas.
abstract final class MealText {
  static IconData icon(MealType type) => switch (type) {
    MealType.breakfast => Icons.free_breakfast_outlined,
    MealType.lunch => Icons.lunch_dining_outlined,
    MealType.dinner => Icons.dinner_dining_outlined,
    MealType.morningSnack ||
    MealType.afternoonSnack ||
    MealType.eveningSnack => Icons.cookie_outlined,
  };

  /// « P 45 g · G 70 g · L 8 g », ou `null` si aucune macro n'est connue.
  static String? macros({double? proteinG, double? carbsG, double? fatG}) {
    final parts = [
      if (proteinG != null) 'P ${grams(proteinG)}',
      if (carbsG != null) 'G ${grams(carbsG)}',
      if (fatG != null) 'L ${grams(fatG)}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  static String? mealMacros(Meal meal) =>
      macros(proteinG: meal.proteinG, carbsG: meal.carbsG, fatG: meal.fatG);

  /// « 120 g », « 1,2 kg » ; arrondi au gramme (au demi-gramme sous 10 g).
  static String grams(double g) {
    if (g >= 1000) return '${FrenchFormat.number((g / 100).round() / 10)} kg';
    final rounded = g < 10 ? (g * 2).round() / 2 : g.roundToDouble();
    return '${FrenchFormat.number(rounded)} g';
  }

  /// « 120 g (2 œufs) » : la mesure ménagère n'est donnée que pour la recette entière,
  /// on ne l'affiche donc que si le repas en reprend toutes les parts.
  static String quantity(Ingredient ingredient, double grams, {required bool wholeRecipe}) {
    final measure = ingredient.householdMeasure;
    return wholeRecipe && measure != null
        ? '${MealText.grams(grams)} ($measure)'
        : MealText.grams(grams);
  }

  /// « cru, en dés »
  static String? details(Ingredient ingredient) {
    final parts = [
      ?ingredient.state,
      ?ingredient.preparation,
      if (ingredient.isOptional) 'facultatif',
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }

  /// « 1 part », « 1,5 parts »
  static String servings(double servings) =>
      '${FrenchFormat.number(servings)} part${servings >= 2 ? 's' : ''}';
}
