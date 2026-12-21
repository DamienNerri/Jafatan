import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/features/nutrition/domain/meal.dart';

/// Plan nutritionnel actif : objectifs **journaliers** et stratégie du coach.
class NutritionPlan {
  const new({
    required this.id,
    required this.title,
    required this.startDate,
    required this.endDate,
    required this.dailyCalories,
    required this.dailyProteinG,
    required this.dailyCarbsG,
    required this.dailyFatG,
    this.dailyWaterMl,
    this.strategy,
    this.freeMealsPerWeek = 0,
  });

  factory fromJson(Json j) => NutritionPlan(
    id: j.string('id'),
    title: j.string('title'),
    strategy: j.stringOrNull('strategy'),
    startDate: j.date('start_date'),
    endDate: j.date('end_date'),
    dailyCalories: j.integer('daily_calories'),
    dailyProteinG: j.integer('daily_protein_g'),
    dailyCarbsG: j.integer('daily_carbs_g'),
    dailyFatG: j.integer('daily_fat_g'),
    dailyWaterMl: j.integerOrNull('daily_water_ml'),
    freeMealsPerWeek: j.integerOrNull('free_meals_per_week') ?? 0,
  );

  final String id;
  final String title;
  final String? strategy;
  final DateTime startDate;
  final DateTime endDate;
  final int dailyCalories;
  final int dailyProteinG;
  final int dailyCarbsG;
  final int dailyFatG;
  final int? dailyWaterMl;

  /// Repas libres autorisés par semaine (« cheat meals »).
  final int freeMealsPerWeek;
}

/// Un repas libre : un moment de la journée laissé sans repas par le coach
/// (ex. pas de dîner le samedi).
typedef FreeMealSlot = ({DateTime date, MealType type});

/// Repère les repas libres parmi [meals] : un moment présent la plupart des jours mais absent
/// d'un jour qui a d'autres repas. Les jours sans aucun repas (hors plan) sont ignorés.
List<FreeMealSlot> findFreeMealSlots(List<Meal> meals) {
  final typesByDay = <DateTime, Set<MealType>>{};
  for (final meal in meals) {
    typesByDay.putIfAbsent(Dates.dateOnly(meal.date), () => {}).add(meal.type);
  }
  final days = typesByDay.keys.toList()..sort();
  if (days.length < 2) return const [];
  return [
    for (final type in MealType.values)
      if (days.where((d) => typesByDay[d]!.contains(type)).length case final count
          when count * 2 > days.length && count < days.length)
        for (final day in days)
          if (!typesByDay[day]!.contains(type)) (date: day, type: type),
  ]..sort((a, b) => a.date.compareTo(b.date));
}
