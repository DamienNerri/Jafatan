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
      ..profile = {
        'id': 'p1',
        'first_name': 'Damien',
        'target_weight_kg': 75,
        'health_data_consent_at': null,
      }
      ..weights.addAll([
        {'id': 'w1', 'measured_on': '2026-10-20', 'weight_kg': 85.5},
        {'id': 'w2', 'measured_on': '2026-11-07', 'weight_kg': 81.4},
      ])
      ..recurring.add({'id': 'r1', 'activity': 'Natation', 'start_time': '18:30:00'})
      ..sessions.addAll([
        sessionJson(
          id: 's1',
          day: tuesday,
          title: 'Natation – endurance',
          activity: 'Natation',
          recurringActivityId: 'r1',
        ),
        sessionJson(id: 's2', day: DateTime(2026, 11, 11), title: 'Renforcement bas du corps'),
        sessionJson(id: 's3', day: DateTime(2026, 11, 15)),
      ])
      ..meals.addAll([
        mealJson(
          id: 'm3',
          day: tuesday,
          type: 'dinner',
          recipe: recipeJson(id: 'rec-3', title: 'Saumon'),
        ),
        mealJson(
          id: 'm1',
          day: tuesday,
          type: 'breakfast',
          recipe: recipeJson(id: 'rec-4', title: 'Porridge'),
        ),
        mealJson(id: 'm2', day: tuesday, type: 'lunch', servings: 1.5),
        mealJson(id: 'm4', day: DateTime(2026, 11, 15), type: 'lunch'),
      ])
      ..activeTrainingPlanId = 'tp1'
      ..activeNutritionPlanId = 'np1';
  });

  Future<void> pumpHome(WidgetTester tester, {bool settle = true}) async {
    await tester.binding.setSurfaceSize(const Size(420, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: api.overrides(today: tuesday, signedInAs: 'p1'),
        child: const App(),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
    }
  }

  testWidgets('affiche la salutation, le planning du jour et le suivi du poids', (tester) async {
    await pumpHome(tester);

    expect(find.text('Mardi 10 novembre'), findsOneWidget);
    expect(find.text('Bonjour Damien 👋'), findsOneWidget);
    expect(find.text('Planning du jour'), findsOneWidget);
    expect(find.text('1 séance'), findsOneWidget);
    expect(find.text('3 repas'), findsOneWidget);
    expect(find.byKey(const Key('session_s1')), findsOneWidget);
    expect(find.text('81,4 kg'), findsOneWidget);
    expect(find.textContaining('Objectif 75 kg'), findsWidgets);
    expect(find.text('Départ 85,5 kg'), findsOneWidget);
    // Programmes à jour : pas de carte de génération.
    expect(find.textContaining('Prévoir la semaine'), findsNothing);
  });

  testWidgets('repas et séance triés par heure, avec l’heure du créneau fixe', (tester) async {
    await pumpHome(tester);

    double top(String key) => tester.getTopLeft(find.byKey(Key(key))).dy;
    expect(top('meal_m1'), lessThan(top('meal_m2'))); // petit-déj < déjeuner
    expect(top('meal_m2'), lessThan(top('session_s1'))); // 12:30 < 18:30
    expect(top('session_s1'), lessThan(top('meal_m3'))); // 18:30 < dîner 20:00
    expect(find.text('18:30 · Natation'), findsOneWidget);
  });

  testWidgets('sélectionner un jour affiche son planning', (tester) async {
    await pumpHome(tester);

    await tester.tap(find.byKey(const Key('day_11')));
    await tester.pumpAndSettle();
    expect(find.text('Planning du mercredi 11 nov.'), findsOneWidget);
    expect(find.text('Renforcement bas du corps'), findsOneWidget);

    await tester.tap(find.byKey(const Key('day_12')));
    await tester.pumpAndSettle();
    expect(find.text('Repos'), findsOneWidget);
    expect(find.text('Rien de prévu ce jour-là'), findsOneWidget);
  });

  testWidgets('« Semaine → » charge la semaine suivante', (tester) async {
    await pumpHome(tester);

    await tester.tap(find.text('Semaine →'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('day_17')), findsOneWidget);
    expect(
      api.requests.where((r) => r.path.endsWith('/meals')).map((r) => r.query['date_from']),
      contains('2026-11-16'),
    );

    await tester.tap(find.text('← Cette semaine'));
    await tester.pumpAndSettle();
    expect(find.text('Planning du jour'), findsOneWidget);
  });

  testWidgets('un repas ouvre sa recette, quantités adaptées aux parts', (tester) async {
    await pumpHome(tester);

    await tester.tap(find.byKey(const Key('meal_m2')));
    await tester.pumpAndSettle();

    expect(find.text('Déjeuner'), findsOneWidget);
    expect(find.text('1,5 part'), findsOneWidget);
    expect(find.text('Blanc de poulet'), findsOneWidget);
    expect(find.text('225 g'), findsOneWidget); // 300 g pour 2 parts × 1,5
    expect(find.text('cru, en dés'), findsOneWidget);
    expect(find.text('780 kcal'), findsOneWidget);
    // La recette est incluse dans le repas : pas d'appel supplémentaire.
    expect(api.paths('GET').where((p) => p.contains('/recipes/')), isEmpty);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Suivi du poids'), findsOneWidget);
  });

  testWidgets('la carte séance ouvre ses trois phases', (tester) async {
    await pumpHome(tester);

    await tester.tap(find.byKey(const Key('session_s1')));
    await tester.pumpAndSettle();

    expect(find.text('ÉCHAUFFEMENT'), findsOneWidget);
    expect(find.text('RETOUR AU CALME'), findsOneWidget);
    expect(find.text('Goblet squat — Haltères réglables'), findsOneWidget);
    expect(find.text('3 × 10 · 10 kg · récup 1 min'), findsOneWidget);
    expect(find.text('mardi 10 nov. · 18:30 · Natation · créneau fixe'), findsOneWidget);
  });

  testWidgets('« Pesée » enregistre le poids du jour', (tester) async {
    await pumpHome(tester);

    await tester.tap(find.text('Pesée'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('weight_input')), '81,2');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(find.text('81,2 kg'), findsOneWidget);
    expect(api.weights.last, containsPair('measured_on', '2026-11-10'));
  });

  testWidgets('la pesée lance le bilan du coach, qu’on peut annuler', (tester) async {
    api.reviewAfterWeighIn = true;
    await pumpHome(tester);
    expect(find.byKey(const Key('weigh_in_review')), findsNothing);

    await tester.tap(find.text('Pesée'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('weight_input')), '81,2');
    await tester.tap(find.text('Enregistrer'));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('Ton coach relit tes séances…'), findsOneWidget);

    final sessionLoads = api.paths('GET').where((p) => p.endsWith('/workout-sessions')).length;
    api.review!
      ..['status'] = 'succeeded'
      ..['result'] = {
        'coach_message': 'Semaine dure : on allège.',
        'undone': false,
        'changes': [
          {
            'session_id': 's2',
            'scheduled_on': '2026-11-11',
            'title': 'Renforcement bas du corps',
            'lines': ['Goblet squat : 10 → 8 reps'],
            'reason': 'effort 9/10',
          },
        ],
      };
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpAndSettle();

    expect(find.text('Semaine dure : on allège.'), findsOneWidget);
    expect(find.text('Goblet squat : 10 → 8 reps'), findsOneWidget);
    expect(
      api.paths('GET').where((p) => p.endsWith('/workout-sessions')).length,
      greaterThan(sessionLoads),
    );

    await tester.tap(find.byKey(const Key('undo_review')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Adaptation annulée'), findsOneWidget);
    expect(find.byKey(const Key('undo_review')), findsNothing);

    await tester.tap(find.byTooltip('Fermer'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('weigh_in_review')), findsNothing);
  });

  testWidgets('bilan échoué : la pesée est gardée ; vieux bilan masqué', (tester) async {
    api.review = {
      'id': 'rev1',
      'status': 'failed',
      'params': {'measured_on': '2026-11-10'},
      'result': null,
      'error': 'Make ne répond pas.',
    };
    await pumpHome(tester);
    expect(find.text('Le bilan n’a pas abouti'), findsOneWidget);
    expect(find.textContaining('Make ne répond pas.'), findsOneWidget);

    api.review!['params'] = {'measured_on': '2026-11-01'};
    await tester.pumpWidget(const SizedBox());
    await pumpHome(tester);
    expect(find.byKey(const Key('weigh_in_review')), findsNothing);
  });

  testWidgets('rappel de pesée quand la dernière date du rythme du coach', (tester) async {
    api.weights.removeLast(); // dernière pesée le 20 oct. : 21 jours
    await pumpHome(tester);

    expect(find.text('C’est le jour de la pesée'), findsOneWidget);
    expect(find.textContaining('il y a 21 jours'), findsOneWidget);
    await tester.tap(find.byKey(const Key('weigh_in_now')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('weight_input')), '84');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('weigh_in_reminder')), findsNothing);
  });

  testWidgets('pas de rappel si la pesée est récente', (tester) async {
    await pumpHome(tester); // dernière pesée le 7 nov., rythme de 7 jours
    expect(find.byKey(const Key('weigh_in_reminder')), findsNothing);
  });

  testWidgets('une seconde pesée le même jour corrige la première (409)', (tester) async {
    api.weights.add({'id': 'w3', 'measured_on': '2026-11-10', 'weight_kg': 81});
    await pumpHome(tester);

    await tester.tap(find.text('Pesée'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('weight_input')), '80,8');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(api.paths('PATCH'), ['/profiles/p1/weights/w3']);
    expect(find.text('80,8 kg'), findsOneWidget);
  });

  testWidgets('génération en cours, puis message du coach et planning rechargé', (tester) async {
    final job = api.addJob('training_week', 'running');
    await pumpHome(tester, settle: false);

    expect(find.text('Ton coach prépare ton programme sportif…'), findsOneWidget);
    final sessionCalls = api.paths('GET').where((p) => p.endsWith('/workout-sessions')).length;

    job
      ..['status'] = 'succeeded'
      ..['result'] = {'coach_message': 'Belle semaine en vue !'};
    await tester.pump(const Duration(milliseconds: 60)); // sondage
    await tester.pumpAndSettle();

    expect(find.text('Ton programme sportif est prêt'), findsOneWidget);
    expect(find.text('Belle semaine en vue !'), findsOneWidget);
    expect(
      api.paths('GET').where((p) => p.endsWith('/workout-sessions')).length,
      greaterThan(sessionCalls),
    );

    await tester.tap(find.byTooltip('Fermer'));
    await tester.pumpAndSettle();
    expect(find.text('Belle semaine en vue !'), findsNothing);
  });

  testWidgets('sans plan nutritionnel : « Préparer » lance la génération', (tester) async {
    api.activeNutritionPlanId = null;
    await pumpHome(tester);

    expect(find.text('Pas de plan nutritionnel en cours'), findsOneWidget);
    await tester.tap(find.text('Préparer'));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 10));

    expect(api.paths('POST'), ['/profiles/p1/nutrition-plans/generate']);
    expect(find.text('Ton coach prépare ton plan nutritionnel…'), findsOneWidget);
  });

  testWidgets('génération échouée : message du serveur et « Réessayer »', (tester) async {
    api.addJob('nutrition_week', 'failed')['error'] = 'Le coach n’a pas pu répondre.';
    await pumpHome(tester);

    expect(find.text('Le coach n’a pas pu répondre.'), findsOneWidget);
    await tester.tap(find.text('Réessayer'));
    await tester.pump(const Duration(milliseconds: 10));

    expect(api.paths('POST'), ['/profiles/p1/nutrition-plans/np1/next-week']);
  });

  testWidgets('la barre d’onglets mène au sport, aux repas et au profil', (tester) async {
    await pumpHome(tester);

    await tester.tap(find.text('Sport'));
    await tester.pumpAndSettle();
    expect(find.text('Remise en forme progressive'), findsOneWidget);

    await tester.tap(find.text('Repas'));
    await tester.pumpAndSettle();
    expect(find.text('Prévu ce jour / objectif'), findsOneWidget);

    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    expect(find.text('Supprimer mon compte et mes données'), findsOneWidget);

    await tester.tap(find.text('Accueil'));
    await tester.pumpAndSettle();
    expect(find.text('Planning du jour'), findsOneWidget);
  });
}
