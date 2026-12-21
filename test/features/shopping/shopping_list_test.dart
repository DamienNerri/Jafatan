import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/core/date/weekday.dart';
import 'package:flutter_app/features/nutrition/domain/recipe.dart';
import 'package:flutter_app/features/shopping/domain/shopping_email.dart';
import 'package:flutter_app/features/shopping/domain/shopping_list.dart';
import 'package:flutter_app/features/shopping/domain/shopping_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final period = (start: DateTime(2026, 11, 17), end: DateTime(2026, 11, 24));

  final list = ShoppingList(
    period: period,
    items: [
      ShoppingItem(
        name: 'Riz basmati',
        quantityG: 480,
        aisle: GroceryAisle.grocery,
        state: 'cru',
        usedIn: const ['Poulet riz'],
      ),
      ShoppingItem(
        name: 'Brocolis',
        quantityG: 600,
        aisle: GroceryAisle.fruitsVegetables,
        usedIn: const ['Poulet riz'],
      ),
      ShoppingItem(
        name: 'Pavé de saumon',
        quantityG: 280,
        aisle: GroceryAisle.meatFish,
        state: 'cru',
        usedIn: const ['Saumon'],
      ),
      ShoppingItem(
        name: 'Citron',
        quantityG: 60,
        aisle: GroceryAisle.fruitsVegetables,
        optional: true,
        usedIn: const ['Saumon'],
      ),
    ],
  );

  group('ShoppingList', () {
    test('range les articles par rayon, dans l’ordre du magasin, puis par nom', () {
      expect(list.byAisle.keys, [
        GroceryAisle.fruitsVegetables,
        GroceryAisle.meatFish,
        GroceryAisle.grocery,
      ]);
      expect(list.byAisle[GroceryAisle.fruitsVegetables]!.map((i) => i.name), [
        'Brocolis',
        'Citron',
      ]);
    });

    test('compte les recettes distinctes', () => expect(list.recipeCount, 2));

    test('clé stable nom + état', () {
      expect(list.items.firstWhere((i) => i.name == 'Riz basmati').key, 'riz basmati|cru');
    });
  });

  group('ShoppingItem', () {
    test('un aliment demandé dans plusieurs états : une ligne, détail par état', () {
      final item = ShoppingItem.fromJson(
        Json.of({
          'name': 'Riz basmati',
          'aisle': 'grocery',
          'state': null,
          'quantity_g': 280,
          'optional': false,
          'used_in': ['Bol', 'Salade'],
          'states': [
            {'state': 'cru', 'quantity_g': 130},
            {'state': 'cuit', 'quantity_g': 150},
          ],
        }),
      );
      expect(item.quantityLabel, '280 g');
      expect(item.details, '130 g cru + 150 g cuit');
      expect(item.key, 'riz basmati|');
    });

    test('ancienne réponse sans `states` : l’état seul', () {
      final item = ShoppingItem.fromJson(
        Json.of({'name': 'Oeufs', 'state': 'cru', 'quantity_g': 120, 'used_in': <String>[]}),
      );
      expect(item.details, 'cru');
      expect(item.states, [(state: 'cru', quantityG: 120.0)]);
    });
  });

  group('ShoppingSettings.nextPeriod', () {
    test('du prochain mardi au mardi suivant (fin exclue)', () {
      const settings = ShoppingSettings();
      final p = settings.nextPeriod(DateTime(2026, 11, 11, 15)); // mercredi
      expect(p.start, DateTime(2026, 11, 17));
      expect(p.end, DateTime(2026, 11, 24));
    });

    test('commence aujourd’hui si c’est le jour des courses', () {
      const settings = ShoppingSettings(shoppingDay: Weekday.wednesday, days: 3);
      final p = settings.nextPeriod(DateTime(2026, 11, 11));
      expect(p.start, DateTime(2026, 11, 11));
      expect(p.end, DateTime(2026, 11, 14));
    });
  });

  group('ShoppingEmail', () {
    test('objet avec la période', () {
      expect(ShoppingEmail.subject(list), 'Liste de courses du mardi 17 nov. au mardi 24 nov.');
    });

    test('corps organisé par rayon, avec l’état, sans les articles déjà en stock', () {
      final body = ShoppingEmail.body(list, excludedKeys: {'brocolis|'});
      expect(body, '''
Repas du mardi 17 nov. au lundi 23 nov. inclus.

FRUITS ET LÉGUMES
- Citron (facultatif) : 60 g

VIANDES ET POISSONS
- Pavé de saumon (cru) : 280 g

ÉPICERIE SALÉE
- Riz basmati (cru) : 480 g''');
    });

    test('un rayon entièrement en stock disparaît du mail', () {
      final body = ShoppingEmail.body(list, excludedKeys: {'pavé de saumon|cru'});
      expect(body, isNot(contains('VIANDES ET POISSONS')));
    });
  });
}
