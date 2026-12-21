import 'package:flutter_app/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_backend.dart';

void main() {
  final tuesday = DateTime(2026, 11, 10);
  late FakeBackend api;

  setUp(() {
    api = FakeBackend()
      ..profile = {'id': 'p1', 'first_name': 'Damien'}
      ..activeTrainingPlanId = 'tp1'
      ..activeNutritionPlanId = 'np1'
      ..meals.add(mealJson(id: 'm9', day: DateTime(2026, 11, 20), type: 'lunch'))
      ..sessions.addAll([
        sessionJson(id: 's1', day: tuesday, title: 'Haut du corps'),
        sessionJson(id: 's2', day: DateTime(2026, 11, 13), title: 'Natation du vendredi'),
        sessionJson(id: 's3', day: DateTime(2026, 11, 18), title: 'Marche rapide'),
      ]);
  });

  Future<void> openSport(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: api.overrides(today: tuesday, signedInAs: 'p1'),
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sport'));
    await tester.pumpAndSettle();
  }

  testWidgets('programme, stratégie et séances par semaine', (tester) async {
    await openSport(tester);

    expect(find.text('Remise en forme progressive'), findsOneWidget);
    expect(find.text('Perdre 5 kg en douceur'), findsOneWidget);
    expect(find.text('La stratégie de ton coach'), findsOneWidget);
    expect(find.text('Cette semaine'), findsOneWidget);
    expect(find.text('Semaine prochaine'), findsOneWidget);
    expect(find.textContaining('Aujourd’hui'), findsOneWidget);
  });

  testWidgets('« J’ai fait cette séance » envoie l’effort ressenti', (tester) async {
    await openSport(tester);

    await tester.tap(find.byKey(const Key('sport_session_s1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('session_done')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('done_confirm')));
    await tester.pumpAndSettle();

    final patch = api.requests.lastWhere((r) => r.method == 'PATCH');
    expect(patch.path, '/profiles/p1/workout-sessions/s1');
    expect(patch.body, containsPair('status', 'done'));
    expect(patch.body, containsPair('perceived_effort', 6));
    expect(find.text('Séance faite · effort 6/10'), findsOneWidget);
  });

  testWidgets('une séance à venir ne peut pas encore être validée', (tester) async {
    await openSport(tester);

    await tester.tap(find.byKey(const Key('sport_session_s3')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('session_done')), findsNothing);
    expect(find.textContaining('le jour J'), findsOneWidget);
  });
}
