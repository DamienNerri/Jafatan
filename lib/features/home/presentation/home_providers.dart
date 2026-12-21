import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/features/nutrition/data/nutrition_repository.dart';
import 'package:flutter_app/features/nutrition/domain/meal.dart';
import 'package:flutter_app/features/training/data/training_repository.dart';
import 'package:flutter_app/features/training/domain/workout_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Jour sélectionné dans le calendrier (aujourd'hui par défaut).
class SelectedDayNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => _today();

  void select(DateTime day) => state = Dates.dateOnly(day);

  void shiftWeek(int weeks) => state = Dates.addDays(state, weeks * DateTime.daysPerWeek);

  void goToToday() => state = _today();

  DateTime _today() => Dates.dateOnly(ref.read(clockProvider)());
}

final selectedDayProvider = NotifierProvider<SelectedDayNotifier, DateTime>(
  SelectedDayNotifier.new,
);

/// Lundi de la semaine affichée. Ne change pas quand on change de jour dans la même semaine,
/// donc les données ne sont rechargées qu'au changement de semaine.
final weekStartProvider = Provider<DateTime>(
  (ref) => Dates.startOfWeek(ref.watch(selectedDayProvider)),
);

/// Repas de la semaine affichée, regroupés par date.
final weekMealsProvider = FutureProvider<Map<DateTime, List<Meal>>>((ref) async {
  final monday = ref.watch(weekStartProvider);
  final meals = await ref
      .watch(nutritionRepositoryProvider)
      .fetchMeals(from: monday, to: Dates.addDays(monday, 6));
  final byDay = <DateTime, List<Meal>>{};
  for (final meal in meals) {
    byDay.putIfAbsent(Dates.dateOnly(meal.date), () => []).add(meal);
  }
  return byDay;
});

/// Séances de la semaine affichée, regroupées par date.
final weekSessionsProvider = FutureProvider<Map<DateTime, List<WorkoutSession>>>((ref) async {
  final monday = ref.watch(weekStartProvider);
  final sessions = await ref
      .watch(trainingRepositoryProvider)
      .fetchSessions(from: monday, to: Dates.addDays(monday, 6));
  final byDay = <DateTime, List<WorkoutSession>>{};
  for (final session in sessions) {
    byDay.putIfAbsent(Dates.dateOnly(session.date), () => []).add(session);
  }
  return byDay;
});
