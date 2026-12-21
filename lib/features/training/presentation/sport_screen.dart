import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/date/day_time.dart';
import 'package:flutter_app/core/format/french_format.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/generation/presentation/generation_banner.dart';
import 'package:flutter_app/features/generation/presentation/generation_providers.dart';
import 'package:flutter_app/features/training/data/training_repository.dart';
import 'package:flutter_app/features/training/domain/training_plan.dart';
import 'package:flutter_app/features/training/domain/workout_session.dart';
import 'package:flutter_app/features/training/presentation/exercise_text.dart';
import 'package:flutter_app/features/training/presentation/session_sheet.dart';
import 'package:flutter_app/shared/widgets/app_error_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Onglet « Sport » : le programme actif, sa stratégie et toutes ses séances,
/// avec leur statut (à faire, faite, pas faite).
class SportScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(activeTrainingPlanProvider);
    final startTimes = ref.watch(recurringStartTimesProvider).value ?? const {};
    final today = Dates.dateOnly(ref.watch(clockProvider)());
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Sport')),
      body: RefreshIndicator(
        onRefresh: () => Future.wait([
          ref.refresh(activeTrainingPlanProvider.future),
          ref.read(planStatesProvider.notifier).refresh(),
        ]),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
          children: [
            const GenerationBanner(),
            switch (plan) {
              AsyncError(:final error) => AppErrorView(message: '$error'),
              AsyncData(value: null) => Text(
                'Pas de programme sportif en cours. Ton coach peut t’en préparer un '
                'depuis la carte ci-dessus.',
                style: text.bodyMedium,
              ),
              AsyncData(value: final p?) => _PlanContent(
                plan: p,
                today: today,
                startTimes: startTimes,
              ),
              _ => const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
            },
          ],
        ),
      ),
    );
  }
}

class _PlanContent extends StatelessWidget {
  const new({required this.plan, required this.today, required this.startTimes});

  final TrainingPlan plan;
  final DateTime today;
  final Map<String, DayTime> startTimes;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final done = plan.sessions.where((s) => s.status == SessionStatus.done).length;
    final past = plan.sessions.where((s) => !s.date.isAfter(today)).length;

    // Séances groupées par semaine (lundi), dans l'ordre.
    final byWeek = <DateTime, List<WorkoutSession>>{};
    for (final s in plan.sessions) {
      byWeek.putIfAbsent(Dates.startOfWeek(s.date), () => []).add(s);
    }
    final thisWeek = Dates.startOfWeek(today);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(20)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(plan.title, style: text.titleLarge),
              const SizedBox(height: 4),
              Text(plan.objective, style: text.bodyMedium),
              const SizedBox(height: 10),
              Text(
                'Du ${FrenchDates.dayLabel(plan.startDate)} au '
                '${FrenchDates.dayLabel(plan.endDate)}',
                style: text.bodySmall,
              ),
              Text(
                '${plan.sessionsPerWeek} séances par semaine · pesée tous les '
                '${plan.weighInEveryDays} jours',
                style: text.bodySmall,
              ),
              if (past > 0) ...[
                const SizedBox(height: 10),
                Text(
                  '$done séance${done > 1 ? 's' : ''} faite${done > 1 ? 's' : ''} sur $past',
                  style: text.labelLarge?.copyWith(color: c.primary),
                ),
              ],
            ],
          ),
        ),
        if (plan.strategy case final strategy?)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('La stratégie de ton coach', style: text.titleSmall),
              children: [Text(strategy, style: text.bodyMedium)],
            ),
          ),
        for (final MapEntry(key: monday, value: sessions) in byWeek.entries) ...[
          const SizedBox(height: 16),
          Text(
            monday == thisWeek
                ? 'Cette semaine'
                : monday == Dates.addDays(thisWeek, 7)
                ? 'Semaine prochaine'
                : 'Semaine du ${FrenchDates.dayLabel(monday)}',
            style: text.titleMedium,
          ),
          const SizedBox(height: 6),
          for (final s in sessions)
            _SessionTile(
              session: s,
              isToday: Dates.isSameDay(s.date, today),
              startTimes: startTimes,
            ),
        ],
      ],
    );
  }
}

class _SessionTile extends StatelessWidget {
  const new({required this.session, required this.isToday, required this.startTimes});

  final WorkoutSession session;
  final bool isToday;
  final Map<String, DayTime> startTimes;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final time = startTimes[session.recurringActivityId];
    final (statusIcon, statusColor) = switch (session.status) {
      SessionStatus.done => (Icons.check_circle, c.primary),
      SessionStatus.skipped => (Icons.remove_circle_outline, c.textMuted),
      SessionStatus.planned => (Icons.radio_button_unchecked, c.textMuted),
    };
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: isToday ? c.primarySoft : null,
      child: ListTile(
        key: Key('sport_session_${session.id}'),
        leading: Icon(ExerciseText.activityIcon(session.activity), color: c.primary),
        title: Text(session.title, style: text.titleSmall),
        subtitle: Text(
          [
            if (isToday) 'Aujourd’hui' else FrenchDates.dayLabel(session.date),
            ?time?.label,
            FrenchFormat.duration(session.duration),
          ].join(' · '),
          style: text.bodySmall,
        ),
        trailing: Icon(statusIcon, color: statusColor),
        onTap: () => showSessionSheet(context, session, time: time),
      ),
    );
  }
}
