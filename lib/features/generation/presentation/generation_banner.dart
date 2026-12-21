import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/generation/domain/generation_job.dart';
import 'package:flutter_app/features/generation/presentation/generation_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Jours prévus restants à partir desquels on propose la semaine suivante. Pour les repas,
/// assez tôt pour garder [shoppingLeadDays] jours avant le premier repas de la semaine.
int _nextWeekThresholdDays(PlanArea area) => area == PlanArea.nutrition ? shoppingLeadDays + 1 : 2;

/// Cartes de l'accueil sur les programmes : génération en cours, message du coach,
/// échec à relancer, semaine suivante à prévoir. Rien quand tout est à jour.
class GenerationBanner extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final states = ref.watch(planStatesProvider).value;
    if (states == null) return const SizedBox.shrink();
    final notifier = ref.read(planStatesProvider.notifier);
    final today = Dates.dateOnly(ref.watch(clockProvider)());

    final cards = [for (final s in states) ?_cardFor(context, s, notifier, today)];
    if (cards.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, card) in cards.indexed) ...[if (i > 0) const SizedBox(height: 10), card],
        ],
      ),
    );
  }

  Widget? _cardFor(BuildContext context, PlanState s, PlanStatesNotifier notifier, DateTime today) {
    final job = s.latestJob;
    final replacing = job?.isMealReplacement ?? false;
    if (s.isGenerating) {
      return _BannerCard(
        key: Key('generating_${s.area.name}'),
        icon: Icons.auto_awesome,
        title: replacing
            ? 'Ton coach remplace les repas concernés…'
            : 'Ton coach prépare ton ${s.area.label}…',
        body: 'Cela prend 1 à 5 minutes. Tu peux fermer l’app, ça continue.',
        progress: true,
      );
    }
    if (notifier.coachMessages[s.area] case final message?) {
      return _BannerCard(
        key: Key('coach_${s.area.name}'),
        icon: Icons.chat_bubble_outline,
        title: replacing ? 'Tes repas ont été remplacés' : 'Ton ${s.area.label} est prêt',
        body: message,
        onClose: () => notifier.dismissMessage(s.area),
      );
    }
    if (job != null && job.status == JobStatus.failed && replacing) {
      // Rien à relancer automatiquement : on ne le signale que le jour même.
      if (today.difference(Dates.dateOnly(job.createdAt.toLocal())).inDays > 0) return null;
      return _BannerCard(
        key: Key('failed_${s.area.name}'),
        icon: Icons.error_outline,
        title: 'Le remplacement des repas n’a pas abouti',
        body: '${job.error ?? 'Réessaie dans un instant.'} Relance-le depuis la liste de courses.',
      );
    }
    if (job != null && job.status == JobStatus.failed) {
      return _BannerCard(
        key: Key('failed_${s.area.name}'),
        icon: Icons.refresh,
        title: 'La préparation de ton ${s.area.label} n’a pas abouti',
        body: job.error ?? 'Réessaie dans un instant.',
        action: 'Réessayer',
        onAction: () => _run(context, notifier, s.area, newPlan: job.isNewPlan),
      );
    }
    if (s.planId == null) {
      return _BannerCard(
        key: Key('no_plan_${s.area.name}'),
        icon: Icons.add_task,
        title: 'Pas de ${s.area.label} en cours',
        body: 'Ton coach peut t’en préparer un, adapté à ton profil.',
        action: 'Préparer',
        onAction: () => _run(context, notifier, s.area, newPlan: true),
      );
    }
    final last = s.lastScheduledDay;
    if (last == null || Dates.daysBetween(today, last) < _nextWeekThresholdDays(s.area)) {
      return _BannerCard(
        key: Key('next_week_${s.area.name}'),
        icon: Icons.event_repeat,
        title: 'Prévoir la semaine suivante',
        body: last == null || last.isBefore(today)
            ? 'Plus rien de prévu dans ton ${s.area.label}.'
            : s.area == PlanArea.nutrition
            ? 'Tes repas sont prévus jusqu’au ${FrenchDates.dayLabel(last)} : prépare la '
                  'suite maintenant pour avoir le temps de faire les courses.'
            : 'Ton ${s.area.label} est prévu jusqu’au ${FrenchDates.dayLabel(last)}',
        action: 'Préparer',
        onAction: () => _run(context, notifier, s.area),
      );
    }
    return null;
  }

  Future<void> _run(
    BuildContext context,
    PlanStatesNotifier notifier,
    PlanArea area, {
    bool newPlan = false,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final error = await notifier.generate(area, newPlan: newPlan);
    if (error != null) messenger.showSnackBar(SnackBar(content: Text(error)));
  }
}

class _BannerCard extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.onAction,
    this.onClose,
    this.progress = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;
  final VoidCallback? onClose;
  final bool progress;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(color: c.primarySoft, borderRadius: BorderRadius.circular(16)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: c.onPrimarySoft, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleSmall?.copyWith(color: c.onPrimarySoft)),
                const SizedBox(height: 4),
                Text(body, style: text.bodyMedium?.copyWith(color: c.text)),
                if (progress) ...[
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: LinearProgressIndicator(
                      borderRadius: BorderRadius.circular(4),
                      color: c.primary,
                      backgroundColor: c.background,
                    ),
                  ),
                ],
                if (action case final label?) ...[
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: onAction,
                    style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                    child: Text(label),
                  ),
                ],
              ],
            ),
          ),
          if (onClose != null)
            IconButton(
              tooltip: 'Fermer',
              visualDensity: VisualDensity.compact,
              onPressed: onClose,
              icon: Icon(Icons.close, size: 18, color: c.onPrimarySoft),
            ),
        ],
      ),
    );
  }
}
