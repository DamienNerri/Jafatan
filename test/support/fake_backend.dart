import 'dart:convert';

import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/api/api_config.dart';
import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/session/session.dart';
import 'package:flutter_app/features/generation/presentation/generation_providers.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Faux serveur BuildYourFuture en mémoire, branché sur l'[ApiClient] via un `MockClient` :
/// les tests passent par le vrai code HTTP et le vrai décodage JSON.
class FakeBackend {
  new({this.profileId = 'p1'});

  final String profileId;

  /// Requêtes reçues : (méthode, chemin, corps décodé).
  final List<({String method, String path, Map<String, String> query, Object? body})> requests = [];

  Map<String, Object?>? profile;
  final List<Map<String, Object?>> weights = [];
  final List<Map<String, Object?>> sessions = [];
  final List<Map<String, Object?>> meals = [];
  final List<Map<String, Object?>> recurring = [];
  final List<Map<String, Object?>> equipment = [];
  final List<Map<String, Object?>> jobs = [];
  List<Map<String, Object?>> shoppingItems = [];
  final List<Map<String, Object?>> emails = [];
  final List<Map<String, Object?>> deviations = [];

  /// Estimation renvoyée par le « coach » pour un écart ; `null` = l'IA a échoué.
  Map<String, Object?>? deviationAnalysis = {
    'estimated_calories': 1250,
    'estimated_protein_g': 45,
    'estimated_carbs_g': 130,
    'estimated_fat_g': 58,
    'ai_adjustment': 'Profite ! Reprends simplement ton plan demain, sans compenser.',
  };

  /// Dernier bilan de pesée ; [reviewAfterWeighIn] : une pesée en lance un.
  Map<String, Object?>? review;
  bool reviewAfterWeighIn = false;
  String? activeTrainingPlanId;
  String? activeNutritionPlanId;
  String nutritionPlanStart = '2026-11-09';

  /// Échecs ponctuels : « MÉTHODE /chemin » → (code HTTP, message), consommés au premier appel.
  final Map<String, (int, String)> failNext = {};

  /// Réponse forcée pour l'envoi de mail : (code HTTP, message).
  (int, String)? emailError;

  http.Client get client => MockClient(_handle);

  /// Surcharges Riverpod : API factice, session en mémoire, horloge figée, sondage rapide.
  List<Override> overrides({required DateTime today, String? signedInAs}) => [
    apiClientProvider.overrideWithValue(
      ApiClient(
        config: const ApiConfig(baseUrl: 'http://api.test', apiKey: 'test-key'),
        httpClient: client,
      ),
    ),
    profileIdStoreProvider.overrideWithValue(MemoryProfileIdStore(signedInAs)),
    clockProvider.overrideWithValue(() => today),
    generationPollIntervalProvider.overrideWithValue(const Duration(milliseconds: 50)),
  ];

  Iterable<String> paths(String method) =>
      requests.where((r) => r.method == method).map((r) => r.path);

  Future<http.Response> _handle(http.Request r) async {
    final path = r.url.path;
    final query = r.url.queryParameters;
    final body = r.body.isEmpty ? null : jsonDecode(r.body);
    requests.add((method: r.method, path: path, query: query, body: body));
    if (r.headers['X-API-Key'] != 'test-key') return _error(403, 'Invalid or missing API key.');

    final base = '/profiles/$profileId';
    final m = '${r.method} $path';
    if (failNext.remove(m) case (final status, final message)) return _error(status, message);
    bool inRange(Map<String, Object?> item, String field) {
      final d = item[field]! as String;
      return d.compareTo(query['date_from'] ?? '') >= 0 &&
          d.compareTo(query['date_to'] ?? '9999') <= 0;
    }

    switch (m) {
      case 'POST /profiles':
        profile = {'id': profileId, ...(body! as Map<String, Object?>)};
        return _ok(profile, 201);
      case _ when m == 'GET $base':
        return profile == null ? _error(404, 'Profil introuvable.') : _ok(profile);
      case _ when m == 'DELETE $base':
        profile = null;
        return _ok(null);
      case _ when m == 'GET $base/weights':
        return _ok([...weights.where((w) => inRange(w, 'measured_on'))]);
      case _ when m == 'POST $base/weights':
        final entry = body! as Map<String, Object?>;
        if (weights.any((w) => w['measured_on'] == entry['measured_on'])) {
          return _error(409, 'Une pesée existe déjà pour ce jour.');
        }
        final created = {'id': 'w${weights.length + 1}', ...entry};
        weights.add(created);
        if (reviewAfterWeighIn) {
          review = {
            'id': 'rev1',
            'kind': 'weigh_in_review',
            'status': 'running',
            'params': {'measured_on': entry['measured_on'], 'weight_kg': entry['weight_kg']},
            'result': null,
            'error': null,
          };
        }
        return _ok(created, 201);
      case _ when m == 'GET $base/weigh-in-reviews/latest':
        return _ok(review);
      case _ when m == 'POST $base/weigh-in-reviews/rev1/undo':
        review!['result'] = {...review!['result']! as Map<String, Object?>, 'undone': true};
        return _ok(review);
      case _ when r.method == 'PATCH' && path.startsWith('$base/weights/'):
        final entry = weights.firstWhere((w) => w['id'] == path.split('/').last)
          ..addAll(body! as Map<String, Object?>);
        return _ok(entry);
      case _ when m == 'POST $base/equipment':
        equipment.add(body! as Map<String, Object?>);
        return _ok({'id': 'e${equipment.length}', ...body as Map<String, Object?>}, 201);
      case _ when m == 'POST $base/recurring-activities':
        final created = {'id': 'r${recurring.length + 1}', ...(body! as Map<String, Object?>)};
        recurring.add(created);
        return _ok(created, 201);
      case _ when m == 'GET $base/recurring-activities':
        return _ok(recurring);
      case _ when m == 'GET $base/workout-sessions':
        return _ok([...sessions.where((s) => inRange(s, 'scheduled_on'))]);
      case _ when m == 'GET $base/meals':
        return _ok([...meals.where((s) => inRange(s, 'scheduled_on'))]);
      case _ when m == 'GET $base/training-plans/active':
        return _ok(
          activeTrainingPlanId == null
              ? null
              : {
                  'id': activeTrainingPlanId,
                  'title': 'Remise en forme progressive',
                  'objective': 'Perdre 5 kg en douceur',
                  'strategy': 'Deux séances de renforcement et la natation.',
                  'start_date': '2026-11-09',
                  'end_date': '2027-01-03',
                  'sessions_per_week': 3,
                  'weigh_in_every_days': 7,
                  'sessions': sessions,
                },
        );
      case _ when m == 'GET $base/nutrition-plans/active':
        return _ok(
          activeNutritionPlanId == null
              ? null
              : {
                  'id': activeNutritionPlanId,
                  'title': 'Déficit modéré',
                  'strategy': 'Déficit de 450 kcal.',
                  'start_date': nutritionPlanStart,
                  'end_date': '2027-01-03',
                  'daily_calories': 1850,
                  'daily_protein_g': 150,
                  'daily_carbs_g': 180,
                  'daily_fat_g': 60,
                  'daily_water_ml': 2000,
                  'free_meals_per_week': 1,
                },
        );
      case _ when r.method == 'PATCH' && path.startsWith('$base/meals/'):
        final meal = meals.firstWhere((x) => x['id'] == path.split('/').last);
        final patch = body! as Map<String, Object?>;
        if (patch['scheduled_on'] case final String day) {
          if (meals.any(
            (x) => x != meal && x['scheduled_on'] == day && x['meal_type'] == meal['meal_type'],
          )) {
            return _error(409, 'Il y a déjà un repas de ce moment prévu ce jour-là.');
          }
        }
        meal.addAll(patch);
        return _ok(meal);
      case _ when r.method == 'PATCH' && path.startsWith('$base/workout-sessions/'):
        final session = sessions.firstWhere((x) => x['id'] == path.split('/').last)
          ..addAll(body! as Map<String, Object?>);
        return _ok(session);
      case _ when m == 'GET $base/shopping-list':
        return _ok({
          'date_from': query['date_from'],
          'date_to': query['date_to'],
          'items': shoppingItems,
        });
      case _ when m == 'POST $base/shopping-list/email':
        if (emailError case (final status, final message)) return _error(status, message);
        emails.add(body! as Map<String, Object?>);
        return _ok({'status': 'sent'}, 202);
      case _ when m == 'POST $base/shopping-list/dislike':
        final food = (body! as Map<String, Object?>)['food']! as String;
        if (!shoppingItems.any((i) => i['name'] == food)) {
          return _error(404, 'Aucun repas prévu ne contient « $food ».');
        }
        return _ok(addJob('meal_replacement', 'pending'), 202);
      case _ when r.method == 'POST' && path.endsWith('/generate'):
        final kind = path.contains('training') ? 'training_plan' : 'nutrition_plan';
        return _ok(addJob(kind, 'pending'), 202);
      case _ when r.method == 'POST' && path.endsWith('/next-week'):
        final kind = path.contains('training') ? 'training_week' : 'nutrition_week';
        return _ok(addJob(kind, 'pending'), 202);
      case _ when m == 'POST $base/food-deviations':
        final input = body! as Map<String, Object?>;
        if (input['meal_id'] case final String mealId) {
          meals.firstWhere((x) => x['id'] == mealId)['status'] = 'replaced';
        }
        final created = <String, Object?>{
          'id': 'd${deviations.length + 1}',
          'meal_type': null,
          'trigger': null,
          'meal_id': null,
          'items': <Object?>[],
          'estimated_calories': null,
          'ai_adjustment': null,
          ...input,
          ...?deviationAnalysis,
        };
        deviations.add(created);
        return _ok(created, 201);
      case _ when m == 'GET $base/food-deviations':
        return _ok([...deviations.where((d) => inRange(d, 'occurred_on'))]);
      case _ when r.method == 'DELETE' && path.startsWith('$base/food-deviations/'):
        deviations.removeWhere((d) => d['id'] == path.split('/').last);
        return _ok(null);
      case _ when m == 'GET $base/generation-jobs':
        return _ok(jobs.reversed.toList());
    }
    return _error(404, 'Route inconnue du faux serveur : $m');
  }

  Map<String, Object?> addJob(String kind, String status, {String? coachMessage}) {
    final job = <String, Object?>{
      'id': 'job${jobs.length + 1}',
      'kind': kind,
      'status': status,
      'params': <String, Object?>{},
      'result': coachMessage == null ? null : {'coach_message': coachMessage},
      'error': null,
      'created_at': '2026-11-10T08:00:00Z',
    };
    jobs.add(job);
    return job;
  }

  static http.Response _ok(Object? data, [int status = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode({'success': true, 'message': 'ok', 'data': data})),
    status,
    headers: {'content-type': 'application/json'},
  );

  static http.Response _error(int status, String message) => http.Response.bytes(
    utf8.encode(
      jsonEncode({
        'success': false,
        'error_code': 'HTTP_$status',
        'message': message,
        'details': null,
      }),
    ),
    status,
    headers: {'content-type': 'application/json'},
  );
}

class MemoryProfileIdStore implements ProfileIdStore {
  new(this._id);

  String? _id;

  @override
  Future<String?> read() async => _id;

  @override
  Future<void> write(String profileId) async => _id = profileId;

  @override
  Future<void> clear() async => _id = null;
}

// --- Données d'exemple, au format de l'API ------------------------------------

Map<String, Object?> recipeJson({
  String id = 'rec-1',
  String title = 'Poulet, riz basmati, brocolis',
  int servings = 2,
  int calories = 520,
  List<Map<String, Object?>>? ingredients,
}) => {
  'id': id,
  'title': title,
  'description': null,
  'servings': servings,
  'prep_time_minutes': 10,
  'cook_time_minutes': 15,
  'difficulty': 'easy',
  'ingredients':
      ingredients ??
      [
        {
          'name': 'Blanc de poulet',
          'quantity_g': 300,
          'state': 'cru',
          'preparation': 'en dés',
          'household_measure': null,
          'is_optional': false,
          'aisle': 'meat_fish',
        },
        {
          'name': 'Riz basmati',
          'quantity_g': 160,
          'state': 'cru',
          'preparation': null,
          'household_measure': null,
          'is_optional': false,
          'aisle': 'grocery',
        },
      ],
  'steps': [
    {'order': 2, 'instruction': 'Saisir le poulet.', 'duration_minutes': 8},
    {'order': 1, 'instruction': 'Cuire le riz.', 'duration_minutes': 11, 'temperature_c': null},
  ],
  'kitchen_equipment': ['poêle'],
  'tags': <String>[],
  'storage_tips': '3 jours au réfrigérateur',
  'calories_per_serving': calories,
  'protein_g_per_serving': 42,
  'carbs_g_per_serving': 48,
  'fat_g_per_serving': 14,
  'fiber_g_per_serving': null,
  'is_favorite': false,
};

Map<String, Object?> mealJson({
  required String id,
  required DateTime day,
  required String type,
  double servings = 1,
  Map<String, Object?>? recipe,
}) => {
  'id': id,
  'plan_id': 'np1',
  'scheduled_on': _iso(day),
  'meal_type': type,
  'servings': servings,
  'status': 'planned',
  'eaten_ratio': null,
  'hunger_after': null,
  'rating': null,
  'feedback': null,
  'recipe': recipe ?? recipeJson(),
};

Map<String, Object?> sessionJson({
  required String id,
  required DateTime day,
  String title = 'Renforcement haut du corps',
  String activity = 'Renforcement',
  String? recurringActivityId,
}) => {
  'id': id,
  'plan_id': 'tp1',
  'recurring_activity_id': recurringActivityId,
  'scheduled_on': _iso(day),
  'title': title,
  'activity': activity,
  'duration_minutes': 45,
  'intensity': 'moderate',
  'instructions': 'Pense à bien t’hydrater.',
  'estimated_calories': 320,
  'status': 'planned',
  'completed_at': null,
  'perceived_effort': null,
  'feedback': null,
  'exercises': [
    {'phase': 'warmup', 'name': 'Marche sur tapis', 'duration_seconds': 300, 'speed_kmh': 5.5},
    {
      'phase': 'main',
      'name': 'Goblet squat',
      'equipment': 'Haltères réglables',
      'sets': 3,
      'reps': 10,
      'weight_kg': 10,
      'rest_seconds': 60,
    },
    {'phase': 'cooldown', 'name': 'Étirements', 'duration_seconds': 240},
  ],
};

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
