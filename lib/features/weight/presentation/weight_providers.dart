import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/features/weight/data/weight_repository.dart';
import 'package:flutter_app/features/weight/domain/weight_entry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Durée d'historique chargée en une fois ; le graphique filtre ensuite localement.
const weightHistoryDays = 365;

final weightHistoryProvider = FutureProvider<List<WeightEntry>>((ref) {
  final today = Dates.dateOnly(ref.watch(clockProvider)());
  return ref
      .watch(weightRepositoryProvider)
      .fetchWeightHistory(from: Dates.addDays(today, -weightHistoryDays), to: today);
});
