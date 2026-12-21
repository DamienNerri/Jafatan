import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/date/day_time.dart';
import 'package:flutter_app/core/format/french_format.dart';
import 'package:flutter_app/core/router/app_router.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/home/presentation/home_providers.dart';
import 'package:flutter_app/features/home/presentation/widgets/day_selector.dart';
import 'package:flutter_app/features/nutrition/domain/meal.dart';
import 'package:flutter_app/features/nutrition/presentation/meal_text.dart';
import 'package:flutter_app/features/training/data/training_repository.dart';
import 'package:flutter_app/features/training/domain/workout_session.dart';
import 'package:flutter_app/features/training/presentation/exercise_text.dart';
import 'package:flutter_app/features/training/presentation/session_sheet.dart';
import 'package:flutter_app/shared/widgets/app_error_view.dart';
import 'package:flutter_app/shared/widgets/planning_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Heure d'une séance sans créneau fixe : en fin de journée, avant le dîner.
const _defaultSessionTime = DayTime(18);

/// « Planning du jour » : sélecteur de jour, résumé, puis repas et séances triés par heure.
class DayPlanningSection extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(selectedDayProvider);
    final today = Dates.dateOnly(ref.watch(clockProvider)());
    final sessions = ref.watch(weekSessionsProvider);
    final meals = ref.watch(weekMealsProvider);
    // Facultatif : sans les heures des créneaux fixes, les séances sont placées à 18:00.
    final startTimes = ref.watch(recurringStartTimesProvider).value ?? const {};
    final notifier = ref.read(selectedDayProvider.notifier);
    final isCurrentWeek = ref.watch(weekStartProvider) == Dates.startOfWeek(today);
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                Dates.isSameDay(day, today)
                    ? 'Planning du jour'
                    : 'Planning du ${FrenchDates.dayLabel(day)}',
                style: text.titleLarge,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: c.primary,
                textStyle: text.labelLarge,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: isCurrentWeek ? () => notifier.shiftWeek(1) : notifier.goToToday,
              child: Text(isCurrentWeek ? 'Semaine →' : '← Cette semaine'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        const DaySelector(),
        const SizedBox(height: 14),
        switch ((sessions, meals)) {
          (AsyncError(:final error), _) ||
          (_, AsyncError(:final error)) => AppErrorView(message: '$error'),
          (AsyncData(value: final s), AsyncData(value: final m)) => _DayContent(
            sessions: s[day] ?? const [],
            meals: m[day] ?? const [],
            startTimes: startTimes,
          ),
          _ => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        },
      ],
    );
  }
}

class _DayContent extends StatelessWidget {
  const new({required this.sessions, required this.meals, required this.startTimes});

  final List<WorkoutSession> sessions;
  final List<Meal> meals;
  final Map<String, DayTime> startTimes;

  @override
  Widget build(BuildContext context) {
    final kcal = meals.fold(0, (sum, m) => sum + m.calories);

    final entries = <({DayTime time, Widget card})>[
      for (final meal in meals)
        (
          time: meal.type.usualTime,
          card: PlanningCard(
            key: Key('meal_${meal.id}'),
            icon: MealText.icon(meal.type),
            overline: meal.type.label,
            title: meal.recipe.title,
            infos: [
              (icon: Icons.local_fire_department_outlined, label: '${meal.calories} kcal'),
              if (meal.recipe.totalTime > Duration.zero)
                (icon: Icons.schedule, label: FrenchFormat.duration(meal.recipe.totalTime)),
            ],
            onTap: () => context.push(AppRoutes.recipe(meal.recipe.id), extra: meal),
          ),
        ),
      for (final session in sessions)
        if (startTimes[session.recurringActivityId] case final start)
          (
            time: start ?? _defaultSessionTime,
            card: PlanningCard(
              key: Key('session_${session.id}'),
              highlighted: true,
              icon: ExerciseText.activityIcon(session.activity),
              overline: [?start?.label, session.activity].join(' · '),
              title: session.title,
              infos: [
                (icon: Icons.schedule, label: FrenchFormat.duration(session.duration)),
                (
                  icon: Icons.format_list_bulleted,
                  label:
                      '${session.exercises.length} exercice'
                      '${session.exercises.length > 1 ? 's' : ''}',
                ),
              ],
              onTap: () => showSessionSheet(context, session, time: start),
            ),
          ),
    ]..sort((a, b) => a.time.compareTo(b.time));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (meals.isNotEmpty) _SummaryChip('${_thousands(kcal)} kcal'),
            if (sessions.isNotEmpty)
              _SummaryChip('${sessions.length} séance${sessions.length > 1 ? 's' : ''}'),
            if (meals.isNotEmpty) _SummaryChip('${meals.length} repas'),
            if (sessions.isEmpty) const _SummaryChip('Repos'),
          ],
        ),
        const SizedBox(height: 14),
        if (entries.isEmpty)
          Text('Rien de prévu ce jour-là', style: Theme.of(context).textTheme.bodySmall)
        else
          for (final (index, entry) in entries.indexed) ...[
            if (index > 0) const SizedBox(height: 10),
            entry.card,
          ],
      ],
    );
  }

  /// « 1 850 » (espace insécable fine comme séparateur de milliers).
  static String _thousands(int v) =>
      v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ' ');
}

class _SummaryChip extends StatelessWidget {
  const new(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: c.primarySoft, borderRadius: BorderRadius.circular(20)),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: c.onPrimarySoft),
      ),
    );
  }
}
