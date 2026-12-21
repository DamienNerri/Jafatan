import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/features/nutrition/domain/recipe.dart';
import 'package:flutter_app/features/nutrition/presentation/meal_text.dart';

/// Période couverte par une liste de courses : du jour `start` inclus au jour `end` exclu
/// (« du mardi au mardi » = les repas du mardi au lundi suivant).
typedef ShoppingPeriod = ({DateTime start, DateTime end});

/// Grammes d'un aliment dans un état donné (« cru », « cuit »…, ou sans état).
typedef ShoppingStateQuantity = ({String? state, double quantityG});

/// Un article à acheter : quantité cumulée des repas prévus, en grammes, avec son état
/// (« cru », « cuit »…). Un même aliment n'apparaît qu'une fois : s'il est demandé dans
/// plusieurs états, [state] est `null` et [states] donne le détail.
class ShoppingItem {
  new({
    required this.name,
    required this.quantityG,
    this.aisle = GroceryAisle.other,
    this.state,
    this.optional = false,
    this.purchaseHint,
    List<String> usedIn = const [],
    List<ShoppingStateQuantity>? states,
  }) : usedIn = List.unmodifiable(usedIn),
       states = List.unmodifiable(states ?? [(state: state, quantityG: quantityG)]);

  factory fromJson(Json j) => ShoppingItem(
    name: j.string('name'),
    quantityG: j.number('quantity_g'),
    aisle: GroceryAisle.parse(j.stringOrNull('aisle')),
    state: j.stringOrNull('state'),
    optional: j.booleanOrNull('optional') ?? false,
    usedIn: j.strings('used_in'),
    purchaseHint: j.stringOrNull('purchase_hint'),
    // `states` absent : ancienne API, une ligne par (nom, état).
    states: j.raw['states'] != null
        ? [
            for (final s in j.objects('states'))
              (state: s.stringOrNull('state'), quantityG: s.number('quantity_g')),
          ]
        : null,
  );

  final String name;
  final double quantityG;
  final GroceryAisle aisle;
  final String? state;

  /// Facultatif dans toutes les recettes où il apparaît.
  final bool optional;

  /// Ce qu'on achète vraiment : « 2 galettes · 1 paquet (≈ 130 g) » (calculé par l'API).
  final String? purchaseHint;

  /// Titres des recettes qui l'utilisent.
  final List<String> usedIn;

  /// Détail des grammes par état ; une seule entrée si l'état est le même partout.
  final List<ShoppingStateQuantity> states;

  /// Identifiant stable (nom + état), pour cocher un article.
  String get key => '${name.trim().toLowerCase()}|${state ?? ''}';

  /// « 925 g », « 1,2 kg »
  String get quantityLabel => MealText.grams(quantityG);

  /// « cru, facultatif », « 300 g cru + 200 g cuit », ou `null`.
  String? get details {
    final byState = states.length > 1
        ? states.map((s) => [MealText.grams(s.quantityG), ?s.state].join(' ')).join(' + ')
        : state;
    final parts = [?byState, if (optional) 'facultatif'];
    return parts.isEmpty ? null : parts.join(', ');
  }
}

/// Liste de courses d'une période, organisée par rayon.
class ShoppingList {
  new({required this.period, required List<ShoppingItem> items, this.fromAfternoon = false})
    : items = List.unmodifiable(
        <ShoppingItem>[...items]..sort(
          (a, b) => a.aisle.index != b.aisle.index
              ? a.aisle.index.compareTo(b.aisle.index)
              : a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        ),
      );

  final ShoppingPeriod period;

  /// Du goûter du premier jour au déjeuner du jour de fin, au lieu de jours entiers.
  final bool fromAfternoon;

  /// Triés par rayon (ordre du magasin) puis par nom.
  final List<ShoppingItem> items;

  bool get isEmpty => items.isEmpty;

  /// Nombre de recettes différentes à préparer.
  int get recipeCount => items.expand((i) => i.usedIn).toSet().length;

  /// Articles regroupés par rayon, dans l'ordre du magasin ; les rayons vides sont absents.
  Map<GroceryAisle, List<ShoppingItem>> get byAisle {
    final result = <GroceryAisle, List<ShoppingItem>>{};
    for (final item in items) {
      result.putIfAbsent(item.aisle, () => []).add(item);
    }
    return result;
  }
}
