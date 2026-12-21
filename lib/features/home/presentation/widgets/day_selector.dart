import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/home/presentation/home_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Sélecteur de jour de la semaine affichée. Un point signale une séance prévue.
/// Glisser horizontalement change de semaine.
class DaySelector extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedDayProvider);
    final monday = ref.watch(weekStartProvider);
    final sessions = ref.watch(weekSessionsProvider).value ?? const {};
    final notifier = ref.read(selectedDayProvider.notifier);

    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity.abs() < 200) return;
        notifier.shiftWeek(velocity < 0 ? 1 : -1);
      },
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < DateTime.daysPerWeek; i++)
            _DayCell(
              day: Dates.addDays(monday, i),
              isSelected: Dates.isSameDay(Dates.addDays(monday, i), selected),
              hasSession: sessions[Dates.addDays(monday, i)]?.isNotEmpty ?? false,
              onTap: () => notifier.select(Dates.addDays(monday, i)),
            ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const new({
    required this.day,
    required this.isSelected,
    required this.hasSession,
    required this.onTap,
  });

  final DateTime day;
  final bool isSelected;
  final bool hasSession;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;

    return Semantics(
      selected: isSelected,
      button: true,
      label: '${FrenchDates.dayLabel(day)}${hasSession ? ', séance prévue' : ''}',
      excludeSemantics: true,
      child: Material(
        color: isSelected ? c.primary : c.surface,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('day_${day.day}'),
          onTap: onTap,
          child: SizedBox(
            width: 42,
            height: 62,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  FrenchDates.weekdayLetter(day),
                  style: text.labelMedium?.copyWith(
                    color: isSelected ? c.onPrimary.withValues(alpha: 0.82) : c.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${day.day}',
                  style: text.titleMedium?.copyWith(
                    fontSize: 16,
                    color: isSelected ? c.onPrimary : c.text,
                  ),
                ),
                if (hasSession) ...[
                  const SizedBox(height: 4),
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: isSelected ? c.onPrimary : c.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
