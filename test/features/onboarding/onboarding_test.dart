import 'package:flutter_app/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_backend.dart';

void main() {
  late FakeBackend api;

  setUp(() => api = FakeBackend());

  Future<void> start(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: api.overrides(today: DateTime(2026, 11, 13)),
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('onboarding_next')));
    await tester.pumpAndSettle();
  }

  /// Remplit tous les écrans jusqu'au récapitulatif.
  Future<void> fillUntilSummary(WidgetTester tester) async {
    // 1. Identité
    await tester.enterText(find.byKey(const Key('onb_first_name')), 'Camille');
    await tester.tap(find.byKey(const Key('onb_birth_date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sex_female')));
    await tester.enterText(find.byKey(const Key('onb_height')), '168');
    await next(tester);
    // 2. Objectif
    await tester.enterText(find.byKey(const Key('onb_weight')), '82,5');
    await tester.enterText(find.byKey(const Key('onb_target_weight')), '70');
    await next(tester);
    // 3. Quotidien
    await tester.tap(find.byKey(const Key('activity_sedentary')));
    await next(tester);
    // 4. Alimentation
    await tester.enterText(find.byKey(const Key('onb_allergies')), 'arachide');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('arachide'), findsOneWidget);
    await next(tester);
    // 5. Sport : 3 séances par défaut, donc 3 jours disponibles
    for (final day in [1, 3, 5]) {
      await tester.tap(find.byKey(Key('weekday_$day')));
      await tester.pump();
    }
    await next(tester);
    // 6. Créneau fixe : natation le mardi
    await tester.tap(find.byKey(const Key('add_recurring')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('recurring_activity')), 'Natation');
    await tester.tap(find.byKey(const Key('recurring_day_2')));
    await tester.tap(find.byKey(const Key('sheet_save')));
    await tester.pumpAndSettle();
    expect(find.text('Natation'), findsOneWidget);
    await next(tester);
    // 7. Santé : pas de consentement
    expect(find.byKey(const Key('onb_health_consent')), findsOneWidget);
    await next(tester);
    expect(find.text('C’est parti !'), findsOneWidget);
  }

  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  testWidgets('sans profil, l’app ouvre l’inscription et vérifie chaque écran', (tester) async {
    await start(tester);

    expect(find.text('Faisons connaissance'), findsOneWidget);
    await next(tester);
    expect(find.text('Indique ton prénom.'), findsOneWidget);
    expect(api.requests, isEmpty);
  });

  testWidgets('inscription complète : profil, poids, créneau, puis les deux générations', (
    tester,
  ) async {
    await start(tester);
    await fillUntilSummary(tester);

    await tester.tap(find.text('Créer mon programme'));
    await pumpFrames(tester);

    expect(api.paths('POST'), [
      '/profiles',
      '/profiles/p1/weights',
      '/profiles/p1/recurring-activities',
      '/profiles/p1/training-plans/generate',
      '/profiles/p1/nutrition-plans/generate',
    ]);
    final profile = api.requests.first.body! as Map<String, Object?>;
    expect(profile, containsPair('first_name', 'Camille'));
    expect(profile, containsPair('sex', 'female'));
    expect(profile, containsPair('height_cm', 168.0));
    expect(profile, containsPair('target_weight_kg', 70.0));
    expect(profile, containsPair('activity_level', 'sedentary'));
    expect(profile['allergies'], ['arachide']);
    expect(profile['available_days'], [0, 2, 4]); // 0 = lundi côté API
    // Sans consentement, aucune donnée de santé n'est envoyée.
    expect(profile.keys, isNot(contains('health_data_consent_at')));
    expect(profile.keys, isNot(contains('medical_conditions')));

    // Le sport commence tout de suite, les repas dans 3 jours (le temps des courses).
    Object? startOf(String area) =>
        (api.requests.firstWhere((r) => r.path.contains('$area/generate')).body!
            as Map<String, Object?>)['start_date'];
    expect(startOf('training-plans'), '2026-11-13');
    expect(startOf('nutrition-plans'), '2026-11-16');

    expect(api.weights.single, containsPair('weight_kg', 82.5));
    expect(api.recurring.single, containsPair('weekday', 1)); // mardi
    expect(api.recurring.single, containsPair('activity', 'Natation'));

    // Session ouverte : l'accueil suit les générations.
    expect(find.text('Bonjour Camille 👋'), findsOneWidget);
    expect(find.text('Ton coach prépare ton programme sportif…'), findsOneWidget);
    expect(find.text('Ton coach prépare ton plan nutritionnel…'), findsOneWidget);
  });

  testWidgets('après une erreur, « Réessayer » reprend sans recréer le profil', (tester) async {
    api.failNext['POST /profiles/p1/recurring-activities'] = (500, 'boom');
    await start(tester);
    await fillUntilSummary(tester);

    await tester.tap(find.text('Créer mon programme'));
    await pumpFrames(tester);
    expect(find.byKey(const Key('onboarding_error')), findsOneWidget);
    expect(find.text('C’est parti !'), findsOneWidget);

    await tester.tap(find.text('Créer mon programme'));
    await pumpFrames(tester);

    expect(api.paths('POST').where((p) => p == '/profiles'), hasLength(1));
    expect(api.paths('POST').where((p) => p.endsWith('/weights')), hasLength(1));
    expect(api.recurring, hasLength(1));
    expect(find.text('Bonjour Camille 👋'), findsOneWidget);
  });
}
