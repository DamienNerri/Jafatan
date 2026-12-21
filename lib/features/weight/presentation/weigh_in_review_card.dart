import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/generation/domain/generation_job.dart';
import 'package:flutter_app/features/weight/domain/weigh_in_review.dart';
import 'package:flutter_app/features/weight/presentation/weigh_in_review_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Jours pendant lesquels le bilan reste sur l'accueil.
const _visibleDays = 3;

/// Carte de l'accueil « Bilan de ta pesée » : message du coach, séances adaptées, annulation.
class WeighInReviewCard extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<WeighInReviewCard> createState() => _WeighInReviewCardState();
}

class _WeighInReviewCardState extends ConsumerState<WeighInReviewCard> {
  bool _undoing = false;

  Future<void> _undo(WeighInReview review) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _undoing = true);
    final error = await ref.read(weighInReviewProvider.notifier).undo(review.id);
    if (mounted) setState(() => _undoing = false);
    if (error != null) messenger.showSnackBar(SnackBar(content: Text(error)));
  }

  @override
  Widget build(BuildContext context) {
    final review = ref.watch(weighInReviewProvider).value;
    if (review == null) return const SizedBox.shrink();
    final today = Dates.dateOnly(ref.watch(clockProvider)());
    if (Dates.daysBetween(review.date, today) >= _visibleDays) return const SizedBox.shrink();

    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final inProgress = review.status.inProgress;
    final failed = review.status == JobStatus.failed;
    return Container(
      key: const Key('weigh_in_review'),
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(color: c.primarySoft, borderRadius: BorderRadius.circular(16)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            failed ? Icons.error_outline : Icons.insights_outlined,
            color: c.onPrimarySoft,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  inProgress
                      ? 'Ton coach relit tes séances…'
                      : failed
                      ? 'Le bilan n’a pas abouti'
                      : 'Bilan de ta pesée',
                  style: text.titleSmall?.copyWith(color: c.onPrimarySoft),
                ),
                const SizedBox(height: 4),
                if (inProgress)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, right: 8),
                    child: LinearProgressIndicator(
                      borderRadius: BorderRadius.circular(4),
                      color: c.primary,
                      backgroundColor: c.background,
                    ),
                  )
                else if (failed)
                  Text(
                    'Ta pesée est bien enregistrée et tes séances n’ont pas changé. '
                    '${review.error ?? ''}',
                    style: text.bodyMedium,
                  )
                else
                  ..._result(text, review),
              ],
            ),
          ),
          if (!inProgress)
            IconButton(
              tooltip: 'Fermer',
              visualDensity: VisualDensity.compact,
              onPressed: ref.read(weighInReviewProvider.notifier).dismiss,
              icon: Icon(Icons.close, size: 18, color: c.onPrimarySoft),
            ),
        ],
      ),
    );
  }

  List<Widget> _result(TextTheme text, WeighInReview review) => [
    if (review.message case final message?) Text(message, style: text.bodyMedium),
    for (final a in review.adjustments) ...[
      const SizedBox(height: 10),
      Text('${FrenchDates.dayLabel(a.date)} · ${a.title}', style: text.titleSmall),
      for (final line in a.lines) Text(line, style: text.bodyMedium),
      if (a.reason case final reason?) Text(reason, style: text.bodySmall),
    ],
    if (review.undone) ...[
      const SizedBox(height: 10),
      Text('Adaptation annulée : tes séances sont comme avant.', style: text.titleSmall),
    ] else if (review.adjustments.isNotEmpty) ...[
      const SizedBox(height: 8),
      OutlinedButton(
        key: const Key('undo_review'),
        onPressed: _undoing ? null : () => _undo(review),
        child: const Text('Garder mes séances d’avant'),
      ),
    ],
  ];
}
