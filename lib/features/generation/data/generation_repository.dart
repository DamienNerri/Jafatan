import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/session/session.dart';
import 'package:flutter_app/features/generation/domain/generation_job.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Générations IA des programmes (API : `…/generate`, `…/next-week`, `/generation-jobs`).
class GenerationRepository {
  const new(this._api, this._base);

  final ApiClient _api;
  final String _base;

  /// Lance un nouveau programme (l'ancien sera archivé). 409 si une génération est en cours.
  Future<GenerationJob> generatePlan(PlanArea area, {DateTime? startDate, String? notes}) async =>
      GenerationJob.fromJson(
        Json.of(
          await _api.post('$_base/${area.apiPath}/generate', {
            if (startDate != null) 'start_date': ApiDates.format(startDate),
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        ),
      );

  /// Lance la semaine suivante du programme. 409 si le programme est terminé.
  Future<GenerationJob> generateNextWeek(PlanArea area, String planId, {String? notes}) async =>
      GenerationJob.fromJson(
        Json.of(
          await _api.post('$_base/${area.apiPath}/$planId/next-week', {
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        ),
      );

  /// Générations récentes, les plus récentes d'abord.
  Future<List<GenerationJob>> fetchRecentJobs() async => [
    for (final j in jsonList(await _api.get('$_base/generation-jobs', query: {'limit': '10'})))
      GenerationJob.fromJson(j),
  ];

  /// État des deux programmes : plan actif, dernier jour prévu, dernière génération.
  Future<List<PlanState>> fetchPlanStates(DateTime today) async {
    final (jobs, training, nutrition, meals) = await (
      fetchRecentJobs(),
      _api.get('$_base/training-plans/active'),
      _api.get('$_base/nutrition-plans/active'),
      // Le plan nutritionnel actif ne liste pas ses repas : on regarde les 3 prochaines semaines.
      _api.get(
        '$_base/meals',
        query: {
          'date_from': ApiDates.format(today),
          'date_to': ApiDates.format(Dates.addDays(today, 20)),
        },
      ),
    ).wait;

    DateTime? lastDay(Iterable<Json> items) => items
        .map((j) => j.date('scheduled_on'))
        .fold<DateTime?>(null, (max, d) => max == null || d.isAfter(max) ? d : max);
    GenerationJob? latest(PlanArea area) => jobs.where((j) => j.area == area).firstOrNull;

    final trainingPlan = training == null ? null : Json.of(training);
    return [
      PlanState(
        area: PlanArea.training,
        planId: trainingPlan?.string('id'),
        lastScheduledDay: trainingPlan == null ? null : lastDay(trainingPlan.objects('sessions')),
        latestJob: latest(PlanArea.training),
      ),
      PlanState(
        area: PlanArea.nutrition,
        planId: nutrition == null ? null : Json.of(nutrition).string('id'),
        lastScheduledDay: lastDay(jsonList(meals)),
        latestJob: latest(PlanArea.nutrition),
      ),
    ];
  }
}

final generationRepositoryProvider = Provider<GenerationRepository>(
  (ref) => GenerationRepository(ref.watch(apiClientProvider), ref.watch(profilePathProvider)),
);
