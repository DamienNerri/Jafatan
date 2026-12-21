import 'package:flutter_app/core/api/json.dart';

/// Rayon du magasin, dans l'ordre d'un parcours classique en supermarché.
/// Sert à organiser la liste de courses.
enum GroceryAisle {
  fruitsVegetables('fruits_vegetables', 'Fruits et légumes'),
  bakery('bakery', 'Boulangerie'),
  meatFish('meat_fish', 'Viandes et poissons'),
  dairyEggs('dairy_eggs', 'Crèmerie et œufs'),
  grocery('grocery', 'Épicerie salée'),
  sweetGrocery('sweet_grocery', 'Épicerie sucrée'),
  oilsSpices('oils_spices', 'Huiles, sauces et épices'),
  frozen('frozen', 'Surgelés'),
  drinks('drinks', 'Boissons'),
  other('other', 'Autres');

  new(this.apiValue, this.label);

  final String apiValue;
  final String label;

  /// Valeur absente ou inconnue : « Autres ».
  static GroceryAisle parse(String? value) =>
      values.firstWhere((a) => a.apiValue == value, orElse: () => other);
}

/// Un ingrédient, pesé en grammes pour `Recipe.servings` parts (liquides : 1 ml ≈ 1 g).
class Ingredient {
  const new({
    required this.name,
    required this.quantityG,
    this.state,
    this.preparation,
    this.householdMeasure,
    this.isOptional = false,
    this.aisle = GroceryAisle.other,
  });

  factory fromJson(Json j) => Ingredient(
    name: j.string('name'),
    quantityG: j.number('quantity_g'),
    state: j.stringOrNull('state'),
    preparation: j.stringOrNull('preparation'),
    householdMeasure: j.stringOrNull('household_measure'),
    isOptional: j.booleanOrNull('is_optional') ?? false,
    aisle: GroceryAisle.parse(j.stringOrNull('aisle')),
  );

  final String name;
  final double quantityG;

  /// « cru », « cuit », « égoutté » : important pour peser (« 80 g de riz cru »).
  final String? state;

  /// « en dés », « émincé »…
  final String? preparation;

  /// « 2 œufs », « 1 c. à s. »
  final String? householdMeasure;
  final bool isOptional;
  final GroceryAisle aisle;
}

class RecipeStep {
  const new({
    required this.order,
    required this.instruction,
    this.duration,
    this.temperatureC,
    this.equipment,
    this.tip,
  });

  factory fromJson(Json j) => RecipeStep(
    order: j.integer('order'),
    instruction: j.string('instruction'),
    duration: switch (j.integerOrNull('duration_minutes')) {
      final m? => Duration(minutes: m),
      null => null,
    },
    temperatureC: j.integerOrNull('temperature_c'),
    equipment: j.stringOrNull('equipment'),
    tip: j.stringOrNull('tip'),
  );

  final int order;
  final String instruction;
  final Duration? duration;

  /// Four / cuisson : « Four 200 °C ».
  final int? temperatureC;
  final String? equipment;

  /// Astuce, repère visuel.
  final String? tip;
}

/// Recette détaillée. Ingrédients pour [servings] parts ; valeurs nutritionnelles **par part**.
class Recipe {
  new({
    required this.id,
    required this.title,
    required this.servings,
    required List<Ingredient> ingredients,
    required List<RecipeStep> steps,
    required this.caloriesPerServing,
    this.description,
    this.prepTime = Duration.zero,
    this.cookTime = Duration.zero,
    this.proteinGPerServing,
    this.carbsGPerServing,
    this.fatGPerServing,
    this.fiberGPerServing,
    List<String> kitchenEquipment = const [],
    List<String> tags = const [],
    this.storageTips,
    this.isFavorite = false,
  }) : ingredients = List.unmodifiable(ingredients),
       steps = List.unmodifiable(steps),
       kitchenEquipment = List.unmodifiable(kitchenEquipment),
       tags = List.unmodifiable(tags);

  factory fromJson(Json j) => Recipe(
    id: j.string('id'),
    title: j.string('title'),
    description: j.stringOrNull('description'),
    servings: j.integer('servings'),
    prepTime: Duration(minutes: j.integerOrNull('prep_time_minutes') ?? 0),
    cookTime: Duration(minutes: j.integerOrNull('cook_time_minutes') ?? 0),
    ingredients: [for (final i in j.objects('ingredients')) Ingredient.fromJson(i)],
    steps: [for (final s in j.objects('steps')) RecipeStep.fromJson(s)]
      ..sort((a, b) => a.order.compareTo(b.order)),
    kitchenEquipment: j.strings('kitchen_equipment'),
    tags: j.strings('tags'),
    storageTips: j.stringOrNull('storage_tips'),
    caloriesPerServing: j.integer('calories_per_serving'),
    proteinGPerServing: j.numberOrNull('protein_g_per_serving'),
    carbsGPerServing: j.numberOrNull('carbs_g_per_serving'),
    fatGPerServing: j.numberOrNull('fat_g_per_serving'),
    fiberGPerServing: j.numberOrNull('fiber_g_per_serving'),
    isFavorite: j.booleanOrNull('is_favorite') ?? false,
  );

  final String id;
  final String title;
  final String? description;

  /// Nombre de parts pour lesquelles les quantités d'ingrédients sont données.
  final int servings;
  final Duration prepTime;
  final Duration cookTime;
  final List<Ingredient> ingredients;
  final List<RecipeStep> steps;
  final List<String> kitchenEquipment;
  final List<String> tags;
  final String? storageTips;
  final int caloriesPerServing;
  final double? proteinGPerServing;
  final double? carbsGPerServing;
  final double? fatGPerServing;
  final double? fiberGPerServing;
  final bool isFavorite;

  Duration get totalTime => prepTime + cookTime;
}
