import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/core/session/session.dart';
import 'package:flutter_app/features/weight/domain/weigh_in_review.dart';
import 'package:flutter_app/features/weight/domain/weight_entry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Pesées de l'utilisateur (API : `/weights`).
class WeightRepository {
  const new(this._api, this._base);

  final ApiClient _api;
  final String _base;

  /// Pesées entre [from] et [to] inclus, de la plus ancienne à la plus récente.
  Future<List<WeightEntry>> fetchWeightHistory({
    required DateTime from,
    required DateTime to,
  }) async {
    final data = await _api.get(
      '$_base/weights',
      query: {'date_from': ApiDates.format(from), 'date_to': ApiDates.format(to)},
    );
    return [for (final j in jsonList(data)) WeightEntry.fromJson(j)]
      ..sort((a, b) => a.date.compareTo(b.date));
  }

  /// Enregistre la pesée du jour ; s'il y en a déjà une ce jour-là (409), elle est corrigée.
  Future<WeightEntry> saveWeight(DateTime date, double weightKg) async {
    final day = ApiDates.format(date);
    try {
      return WeightEntry.fromJson(
        Json.of(await _api.post('$_base/weights', {'measured_on': day, 'weight_kg': weightKg})),
      );
    } on ApiException catch (e) {
      if (!e.isConflict) rethrow;
      final existing = await fetchWeightHistory(from: date, to: date);
      if (existing.isEmpty || existing.first.id == null) rethrow;
      return WeightEntry.fromJson(
        Json.of(await _api.patch('$_base/weights/${existing.first.id}', {'weight_kg': weightKg})),
      );
    }
  }

  /// Dernier bilan de pesée, lancé par l'API après une pesée du jour.
  Future<WeighInReview?> fetchLatestReview() async {
    final data = await _api.get('$_base/weigh-in-reviews/latest');
    return data == null ? null : WeighInReview.fromJson(Json.of(data));
  }

  /// Remet les séances encore à faire comme avant le bilan.
  Future<WeighInReview> undoReview(String id) async =>
      WeighInReview.fromJson(Json.of(await _api.post('$_base/weigh-in-reviews/$id/undo')));
}

final weightRepositoryProvider = Provider<WeightRepository>(
  (ref) => WeightRepository(ref.watch(apiClientProvider), ref.watch(profilePathProvider)),
);
