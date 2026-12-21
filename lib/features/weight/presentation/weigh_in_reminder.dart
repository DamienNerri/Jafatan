import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/training/data/training_repository.dart';
import 'package:flutter_app/features/weight/presentation/weight_entry_sheet.dart';
import 'package:flutter_app/features/weight/presentation/weight_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Rythme de pesée par défaut, sans programme sportif actif.
const _defaultWeighInEveryDays = 7;

/// Carte de l'accueil « C'est le jour de la pesée » : affichée quand la dernière pesée date
/// du rythme fixé par le coach (`weigh_in_every_days`) ou plus. Rien sinon.
class WeighInReminder extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(weightHistoryProvider).value;
    if (history == null) return const SizedBox.shrink(); // pas encore chargé
    final every =
        ref.watch(activeTrainingPlanProvider).value?.weighInEveryDays ?? _defaultWeighInEveryDays;
    final today = Dates.dateOnly(ref.watch(clockProvider)());
    final last = history.lastOrNull?.date;
    final since = last == null ? null : Dates.daysBetween(last, today);
    if (since != null && since < every) return const SizedBox.shrink();

    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Container(
      key: const Key('weigh_in_reminder'),
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: c.primarySoft, borderRadius: BorderRadius.circular(16)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.monitor_weight_outlined, color: c.onPrimarySoft),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'C’est le jour de la pesée',
                  style: text.titleSmall?.copyWith(color: c.onPrimarySoft),
                ),
                const SizedBox(height: 4),
                Text(
                  '${since == null ? '' : 'Dernière pesée il y a $since jours (ton coach '
                            'conseille tous les $every jours). '}'
                  'Le matin, à jeun, après être passé aux toilettes : c’est plus comparable.',
                  style: text.bodyMedium,
                ),
                const SizedBox(height: 8),
                FilledButton(
                  key: const Key('weigh_in_now'),
                  onPressed: () => showWeightEntrySheet(context),
                  child: const Text('Me peser'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
