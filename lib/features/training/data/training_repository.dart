import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/core/date/day_time.dart';
import 'package:flutter_app/core/session/session.dart';
import 'package:flutter_app/features/training/domain/training_plan.dart';
import 'package:flutter_app/features/training/domain/workout_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Séances du programme sportif et créneaux fixes (API : `/workout-sessions`,
/// `/recurring-activities`).
class TrainingRepository {
  const new(this._api, this._base);

  final ApiClient _api;
  final String _base;

  /// Séances entre [from] et [to] inclus.
  Future<List<WorkoutSession>> fetchSessions({required DateTime from, required DateTime to}) async {
    final data = await _api.get(
      '$_base/workout-sessions',
      query: {'date_from': ApiDates.format(from), 'date_to': ApiDates.format(to)},
    );
    return [for (final j in jsonList(data)) WorkoutSession.fromJson(j)]
      ..sort((a, b) => a.date.compareTo(b.date));
  }

  /// Programme actif avec ses séances, ou `null` s'il n'y en a pas.
  Future<TrainingPlan?> fetchActivePlan() async {
    final data = await _api.get('$_base/training-plans/active');
    return data == null ? null : TrainingPlan.fromJson(Json.of(data));
  }

  /// Retour après la séance : faite (avec l'effort ressenti) ou pas faite.
  /// C'est ce qui permet au coach d'ajuster la semaine suivante.
  Future<WorkoutSession> giveFeedback(
    String sessionId, {
    required SessionStatus status,
    int? perceivedEffort,
    String? feedback,
    DateTime? completedAt,
  }) async => WorkoutSession.fromJson(
    Json.of(
      await _api.patch('$_base/workout-sessions/$sessionId', {
        'status': status.apiValue,
        'perceived_effort': ?perceivedEffort,
        if (feedback != null && feedback.trim().isNotEmpty) 'feedback': feedback.trim(),
        if (completedAt != null) 'completed_at': completedAt.toUtc().toIso8601String(),
      }),
    ),
  );

  /// Heure de début de chaque créneau fixe, par identifiant (« piscine à 18:30 »).
  Future<Map<String, DayTime>> fetchRecurringStartTimes() async {
    final data = await _api.get('$_base/recurring-activities');
    return {for (final j in jsonList(data)) j.string('id'): ?j.timeOrNull('start_time')};
  }

  /// Calories ajoutées à l'objectif du jour par les créneaux fixes actifs, par jour
  /// ISO (`DateTime.monday` = 1) : « +200 kcal le mardi, jour piscine ».
  Future<Map<int, int>> fetchExtraCaloriesByWeekday() async {
    final data = await _api.get('$_base/recurring-activities');
    final extra = <int, int>{};
    for (final j in jsonList(data)) {
      final kcal = j.integerOrNull('extra_calories') ?? 0;
      if (kcal == 0 || j.booleanOrNull('is_active') == false) continue;
      final weekday = j.integer('weekday') + 1; // API : 0 = lundi
      extra[weekday] = (extra[weekday] ?? 0) + kcal;
    }
    return extra;
  }
}

final trainingRepositoryProvider = Provider<TrainingRepository>(
  (ref) => TrainingRepository(ref.watch(apiClientProvider), ref.watch(profilePathProvider)),
);

final activeTrainingPlanProvider = FutureProvider<TrainingPlan?>(
  (ref) => ref.watch(trainingRepositoryProvider).fetchActivePlan(),
);

/// Supplément calorique des jours de créneau fixe (objectif du jour dans l'onglet Repas).
final extraCaloriesByWeekdayProvider = FutureProvider<Map<int, int>>(
  (ref) => ref.watch(trainingRepositoryProvider).fetchExtraCaloriesByWeekday(),
);

/// Heures des créneaux fixes : placent les séances correspondantes dans le planning du jour.
final recurringStartTimesProvider = FutureProvider<Map<String, DayTime>>(
  (ref) => ref.watch(trainingRepositoryProvider).fetchRecurringStartTimes(),
);
