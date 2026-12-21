import 'package:flutter_app/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_backend.dart';

void main() {
  late FakeBackend api;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = FakeBackend()
      ..profile = {'id': 'p1', 'first_name': 'Damien'}
      ..activeTrainingPlanId = 'tp1'
      ..activeNutritionPlanId = 'np1'
      ..shoppingItems = [
        {
          'name': 'Blanc de poulet',
          'aisle': 'meat_fish',
          'state': 'cru',
          'quantity_g': 925,
          'optional': false,
          'used_in': ['Omelette', 'Poulet patate douce'],
        },
        {
          'name': 'Feta',
          'aisle': 'dairy_eggs',
          'state': null,
          'quantity_g': 80,
          'optional': false,
          'used_in': ['Salade'],
        },
        {
          'name': 'Patate douce',
          'aisle': 'fruits_vegetables',
          'state': 'cru',
          'quantity_g': 1200,
          'optional': false,
          'used_in': ['Poulet patate douce'],
        },
      ];
  });

  Future<void> openShoppingList(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 2800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: api.overrides(today: DateTime(2026, 11, 11), signedInAs: 'p1'), // mercredi
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Liste de courses'));
    await tester.pumpAndSettle();
  }

  Map<String, String> lastShoppingQuery() =>
      api.requests.lastWhere((r) => r.path.endsWith('/shopping-list')).query;

  testWidgets('par défaut : du mardi au mardi, articles de l’API rangés par rayon', (tester) async {
    await openShoppingList(tester);

    expect(find.text('Du mardi 17 nov. au mardi 24 nov.'), findsOneWidget);
    // Courses l'après-midi par défaut : du goûter du mardi au déjeuner du mardi suivant.
    expect(find.text('Du goûter du mar. 17 au déjeuner du mar. 24'), findsOneWidget);
    expect(lastShoppingQuery(), {
      'date_from': '2026-11-17',
      'date_to': '2026-11-24',
      'from_afternoon': 'true',
    });

    expect(find.text('3 recettes'), findsOneWidget);
    expect(find.text('1,2 kg'), findsOneWidget);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Fruits et légumes'), lessThan(top('Viandes et poissons')));
    expect(top('Viandes et poissons'), lessThan(top('Crèmerie et œufs')));
  });

  testWidgets('envoie la liste via l’API, sans les articles cochés', (tester) async {
    await openShoppingList(tester);

    await tester.tap(find.text('Feta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Envoyer à ma sœur'));
    await tester.pumpAndSettle();

    final sent = api.emails.single;
    expect(sent['subject'], 'Liste de courses du mardi 17 nov. au mardi 24 nov.');
    expect(sent['text'], contains('VIANDES ET POISSONS\n- Blanc de poulet (cru) : 925 g'));
    expect(sent['text'], isNot(contains('Feta')));
    expect(sent.containsKey('to'), isFalse); // le destinataire est fixé sur le serveur
    expect(find.text('Liste envoyée à ta sœur'), findsOneWidget);
  });

  testWidgets('une erreur d’envoi du serveur est affichée telle quelle', (tester) async {
    api.emailError = (429, 'Trop d’envois en peu de temps : réessaie dans une heure.');
    await openShoppingList(tester);

    await tester.tap(find.byKey(const Key('send_mail')));
    await tester.pumpAndSettle();
    expect(
      find.text('Envoi impossible : Trop d’envois en peu de temps : réessaie dans une heure.'),
      findsOneWidget,
    );
  });

  testWidgets('le jour et la durée sont réglables et mémorisés', (tester) async {
    await openShoppingList(tester);

    await tester.tap(find.byKey(const Key('shopping_day_saturday')));
    await tester.pumpAndSettle();
    expect(find.text('Du samedi 14 nov. au samedi 21 nov.'), findsOneWidget);

    await tester.tap(find.byTooltip('Un jour de moins'));
    await tester.pumpAndSettle();
    expect(find.text('6 jours'), findsOneWidget);
    expect(lastShoppingQuery(), {
      'date_from': '2026-11-14',
      'date_to': '2026-11-20',
      'from_afternoon': 'true',
    });

    // Jours entiers : l'API reçoit le dernier jour inclus.
    await tester.tap(find.byKey(const Key('from_afternoon')));
    await tester.pumpAndSettle();
    expect(find.text('Repas du sam. 14 au jeu. 19 inclus'), findsOneWidget);
    expect(lastShoppingQuery(), {'date_from': '2026-11-14', 'date_to': '2026-11-19'});

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('shopping.day'), 6);
    expect(prefs.getInt('shopping.days'), 6);
    expect(prefs.getBool('shopping.from_afternoon'), isFalse);
  });

  testWidgets('période sans repas prévus', (tester) async {
    api.shoppingItems = [];
    await openShoppingList(tester);

    expect(find.textContaining('Aucun repas prévu sur cette période.'), findsOneWidget);
    expect(find.byKey(const Key('send_mail')), findsNothing);
  });

  testWidgets('« Je n’aime pas » remplace les repas concernés puis recharge la liste', (
    tester,
  ) async {
    await openShoppingList(tester);

    await tester.tap(find.byKey(const Key('item_menu_patate douce|cru')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Je n’aime pas'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Poulet patate douce'), findsWidgets);
    await tester.tap(find.byKey(const Key('confirm_dislike')));
    await tester.pump();
    await tester.pump();

    final request = api.requests.lastWhere((r) => r.path.endsWith('/shopping-list/dislike'));
    expect(request.body, {
      'food': 'Patate douce',
      'date_from': '2026-11-17',
      'date_to': '2026-11-23',
    });
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.byKey(const Key('replacing_notice')), findsOneWidget);

    // Le coach a fini : la patate douce disparaît de la liste.
    api.jobs.last['status'] = 'succeeded';
    api.jobs.last['result'] = {'coach_message': 'Patate douce remplacée'};
    api.shoppingItems.removeWhere((i) => i['name'] == 'Patate douce');
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pump(const Duration(seconds: 5)); // fin du SnackBar
    expect(find.byKey(const Key('replacing_notice')), findsNothing);
    expect(find.text('Patate douce'), findsNothing);
    expect(find.text('Blanc de poulet'), findsOneWidget);
  });

  testWidgets('« Je n’aime pas » : erreur de l’API affichée', (tester) async {
    await openShoppingList(tester);
    api.failNext['POST /profiles/p1/shopping-list/dislike'] = (429, 'Réessaie demain.');

    await tester.tap(find.byKey(const Key('item_menu_feta|')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Je n’aime pas'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm_dislike')));
    await tester.pumpAndSettle();
    expect(find.text('Réessaie demain.'), findsOneWidget);
  });
}
