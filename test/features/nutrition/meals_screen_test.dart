import 'package:flutter_app/app.dart';
import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/features/nutrition/domain/meal.dart';
import 'package:flutter_app/features/nutrition/domain/nutrition_plan.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_backend.dart';

void main() {
  final tuesday = DateTime(2026, 11, 10);
  DateTime day(int d) => DateTime(2026, 11, d);

  /// Petit-déj, déjeuner, dîner du 10 au 13 ; pas de dîner le 11 (repas libre).
  List<Map<String, Object?>> weekMeals() => [
    for (final d in [10, 11, 12, 13])
      for (final type in ['breakfast', 'lunch', 'dinner'])
        if (!(d == 11 && type == 'dinner'))
          mealJson(
            id: '${type}_$d',
            day: day(d),
            type: type,
            recipe: recipeJson(id: 'r_${type}_$d', title: '$type du $d'),
          ),
  ];

  group('findFreeMealSlots', () {
    test('repère le moment manquant un jour qui a d’autres repas', () {
      final meals = [for (final j in weekMeals()) Meal.fromJson(Json(j))];
      expect(findFreeMealSlots(meals), [(date: day(11), type: MealType.dinner)]);
    });

    test('rien quand tous les jours sont complets', () {
      final meals = [
        for (final j in weekMeals())
          if (j['scheduled_on'] != '2026-11-11') Meal.fromJson(Json(j)),
      ];
      expect(findFreeMealSlots(meals), isEmpty);
    });
  });

  group('Onglet Repas', () {
    late FakeBackend api;

    setUp(() {
      api = FakeBackend()
        ..profile = {'id': 'p1', 'first_name': 'Damien'}
        ..activeTrainingPlanId = 'tp1'
        ..activeNutritionPlanId = 'np1'
        ..sessions.add(sessionJson(id: 's9', day: day(20)))
        ..meals.addAll(weekMeals());
    });

    Future<void> openMeals(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: api.overrides(today: tuesday, signedInAs: 'p1'),
          child: const App(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Repas'));
      await tester.pumpAndSettle();
    }

    testWidgets('objectifs du jour et repas d’aujourd’hui', (tester) async {
      await openMeals(tester);

      expect(find.text('Prévu ce jour / objectif'), findsOneWidget);
      expect(find.text('1560 / 1850 kcal'), findsOneWidget); // 3 × 520
      expect(find.text('breakfast du 10'), findsOneWidget);
      expect(find.byKey(const Key('free_meal_dinner')), findsNothing);
    });

    testWidgets('changer le jour du repas libre déplace le repas de ce jour', (tester) async {
      await openMeals(tester);

      await tester.tap(find.byKey(const Key('meals_day_11_11')));
      await tester.pumpAndSettle();
      expect(find.text('Repas libre · Dîner'), findsOneWidget);

      await tester.tap(find.byKey(const Key('move_free_meal')));
      await tester.pumpAndSettle();
      expect(find.text('Quel jour pour ton repas libre ?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('move_to_11_13'))); // vendredi
      await tester.pumpAndSettle();

      final patch = api.requests.lastWhere((r) => r.method == 'PATCH');
      expect(patch.path, '/profiles/p1/meals/dinner_13');
      expect(patch.body, {'scheduled_on': '2026-11-11'});
      // L'écran affiche le nouveau jour libre, et la liste de courses sera rechargée.
      expect(find.text('Repas libre · Dîner'), findsOneWidget);
      expect(find.textContaining('Repas libre déplacé au vendredi 13 nov. :'), findsOneWidget);
    });

    testWidgets('« Mangé » envoie le retour du repas', (tester) async {
      await openMeals(tester);

      await tester.tap(find.byKey(const Key('meal_status_lunch_10')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mangé').last);
      await tester.pumpAndSettle();

      final patch = api.requests.lastWhere((r) => r.method == 'PATCH');
      expect(patch.path, '/profiles/p1/meals/lunch_10');
      expect(patch.body, {'status': 'eaten', 'eaten_ratio': 1.0});
      expect(find.textContaining('· Mangé'), findsOneWidget);
    });

    testWidgets('déclarer un écart : estimation et conseil du coach', (tester) async {
      await openMeals(tester);

      await tester.tap(find.byKey(const Key('declare_deviation')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('deviation_submit')));
      await tester.pumpAndSettle();
      expect(find.text('Dis à ton coach ce que tu as mangé.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('deviation_description')),
        'Menu Whopper, grande frite, Coca',
      );
      await tester.tap(find.byKey(const Key('deviation_submit')));
      await tester.pumpAndSettle();

      expect(api.deviations.single, containsPair('category', 'fast_food'));
      expect(api.deviations.single, containsPair('occurred_on', '2026-11-10'));
      expect(find.text('≈ 1250 kcal'), findsOneWidget);
      expect(find.textContaining('sans compenser'), findsOneWidget);

      await tester.tap(find.byKey(const Key('deviation_close')));
      await tester.pumpAndSettle();
      expect(find.text('Écarts déclarés'), findsOneWidget);
      expect(find.text('Menu Whopper, grande frite, Coca'), findsOneWidget);
      expect(find.text('Écarts déclarés : ≈ 1250 kcal'), findsOneWidget);

      await tester.tap(find.byTooltip('Supprimer cet écart'));
      await tester.pumpAndSettle();
      expect(api.deviations, isEmpty);
      expect(find.text('Écarts déclarés'), findsNothing);
    });

    testWidgets('« Pas fait, remplacé » remplace le repas prévu', (tester) async {
      api.deviationAnalysis = null; // l'IA échoue : l'écart est quand même enregistré
      await openMeals(tester);

      await tester.tap(find.byKey(const Key('meal_status_dinner_10')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pas fait, remplacé (bar, resto…)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('à la place de « dinner du 10 »'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('deviation_description')), 'Pizza');
      await tester.tap(find.byKey(const Key('dev_cat_restaurant')));
      await tester.tap(find.byKey(const Key('deviation_submit')));
      await tester.pumpAndSettle();

      expect(api.deviations.single, containsPair('meal_id', 'dinner_10'));
      expect(api.deviations.single, containsPair('meal_type', 'dinner'));
      expect(find.textContaining('n’a pas pu estimer'), findsOneWidget);
      await tester.tap(find.byKey(const Key('deviation_close')));
      await tester.pumpAndSettle();
      expect(find.textContaining('· Remplacé'), findsOneWidget);
    });

    testWidgets('repas libre passé : « J’ai mangé… » déclare un écart prévu', (tester) async {
      // Le repas libre du 11 est passé si l'on est le 12.
      await tester.binding.setSurfaceSize(const Size(420, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: api.overrides(today: day(12), signedInAs: 'p1'),
          child: const App(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Repas'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('meals_day_11_11')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('move_free_meal')), findsNothing); // déjà passé
      await tester.tap(find.byKey(const Key('declare_free_meal')));
      await tester.pumpAndSettle();
      expect(find.text('Ton repas libre'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('deviation_description')), 'Menu Big Mac');
      await tester.tap(find.byKey(const Key('deviation_submit')));
      await tester.pumpAndSettle();

      expect(api.deviations.single, containsPair('is_planned', true));
      expect(api.deviations.single, containsPair('trigger', 'planned'));
      expect(api.deviations.single, containsPair('occurred_on', '2026-11-11'));
    });

    testWidgets('plan qui commence plus tard : le temps de faire les courses', (tester) async {
      api
        ..nutritionPlanStart = '2026-11-13'
        ..meals.removeWhere((m) => m['scheduled_on'] != '2026-11-13');
      await openMeals(tester);

      expect(find.textContaining('Ton plan commence le vendredi 13 nov.'), findsOneWidget);
      // Repas prévus jusqu'à J+3 : la semaine suivante est proposée assez tôt.
      expect(find.text('Prévoir la semaine suivante'), findsOneWidget);
    });
  });
}
