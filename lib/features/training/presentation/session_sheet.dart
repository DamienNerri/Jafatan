import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/date/day_time.dart';
import 'package:flutter_app/core/format/french_format.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/home/presentation/home_providers.dart';
import 'package:flutter_app/features/training/data/training_repository.dart';
import 'package:flutter_app/features/training/domain/workout_session.dart';
import 'package:flutter_app/features/training/presentation/exercise_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Détail d'une séance en feuille du bas : échauffement, séance, retour au calme,
/// puis le retour de l'utilisateur (faite, effort ressenti / pas faite).
Future<void> showSessionSheet(BuildContext context, WorkoutSession session, {DayTime? time}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      builder: (context, controller) =>
          _SessionDetail(session: session, time: time, controller: controller),
    ),
  );
}

class _SessionDetail extends ConsumerStatefulWidget {
  const new({required this.session, required this.time, required this.controller});

  final WorkoutSession session;
  final DayTime? time;
  final ScrollController controller;

  @override
  ConsumerState<_SessionDetail> createState() => _SessionDetailState();
}

class _SessionDetailState extends ConsumerState<_SessionDetail> {
  late WorkoutSession _session = widget.session;
  bool _saving = false;

  Future<void> _send({required SessionStatus status, int? effort, String? feedback}) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final updated = await ref
          .read(trainingRepositoryProvider)
          .giveFeedback(
            _session.id,
            status: status,
            perceivedEffort: effort,
            feedback: feedback,
            completedAt: status == SessionStatus.done ? ref.read(clockProvider)() : null,
          );
      ref
        ..invalidate(weekSessionsProvider)
        ..invalidate(activeTrainingPlanProvider);
      if (mounted) setState(() => _session = updated);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _done() async {
    final result = await showDialog<({int effort, String comment})>(
      context: context,
      builder: (_) => const _DoneDialog(),
    );
    if (result != null) {
      await _send(status: SessionStatus.done, effort: result.effort, feedback: result.comment);
    }
  }

  Future<void> _skipped() async {
    final reason = await showDialog<String>(context: context, builder: (_) => const _SkipDialog());
    if (reason != null) await _send(status: SessionStatus.skipped, feedback: reason);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final session = _session;
    final today = Dates.dateOnly(ref.watch(clockProvider)());

    return ListView(
      controller: widget.controller,
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
      children: [
        Text(
          [
            FrenchDates.dayLabel(session.date),
            ?widget.time?.label,
            session.activity,
            if (session.recurringActivityId != null) 'créneau fixe',
          ].join(' · '),
          style: text.labelMedium,
        ),
        const SizedBox(height: 2),
        Text(session.title, style: text.titleLarge),
        const SizedBox(height: 6),
        Text(
          [
            FrenchFormat.duration(session.duration),
            'intensité ${session.intensity.label.toLowerCase()}',
            if (session.estimatedCalories case final kcal?) '≈ $kcal kcal',
          ].join(' · '),
          style: text.bodySmall,
        ),
        if (session.instructions case final instructions?) ...[
          const SizedBox(height: 12),
          Text(instructions, style: text.bodyMedium),
        ],
        for (final phase in ExercisePhase.values) ..._phase(c, text, phase),
        const SizedBox(height: 24),
        switch (session.status) {
          SessionStatus.done => _StatusNote(
            icon: Icons.check_circle,
            text: [
              'Séance faite',
              if (session.perceivedEffort case final e?) 'effort $e/10',
            ].join(' · '),
            comment: session.feedback,
          ),
          SessionStatus.skipped => _StatusNote(
            icon: Icons.event_busy,
            text: 'Séance pas faite',
            comment: session.feedback,
          ),
          SessionStatus.planned when session.date.isAfter(today) => Text(
            'Tu pourras indiquer comment s’est passée la séance le jour J.',
            style: text.bodySmall,
          ),
          SessionStatus.planned => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                key: const Key('session_done'),
                onPressed: _saving ? null : _done,
                icon: const Icon(Icons.check),
                label: const Text('J’ai fait cette séance'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                key: const Key('session_skipped'),
                onPressed: _saving ? null : _skipped,
                child: const Text('Je ne l’ai pas faite'),
              ),
            ],
          ),
        },
      ],
    );
  }

  List<Widget> _phase(AppColors c, TextTheme text, ExercisePhase phase) {
    final exercises = _session.phase(phase);
    if (exercises.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(
          phase.label.toUpperCase(),
          style: text.labelSmall?.copyWith(letterSpacing: 0.9),
        ),
      ),
      for (final e in exercises)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(Icons.circle, size: 8, color: c.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.equipment == null ? e.name : '${e.name} — ${e.equipment}',
                      style: text.titleSmall,
                    ),
                    if (ExerciseText.describe(e) case final d when d.isNotEmpty)
                      Text(d, style: text.bodyMedium),
                    if (e.notes case final notes?) Text(notes, style: text.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
    ];
  }
}

class _StatusNote extends StatelessWidget {
  const new({required this.icon, required this.text, this.comment});

  final IconData icon;
  final String text;
  final String? comment;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.primarySoft, borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: c.onPrimarySoft),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: t.titleSmall?.copyWith(color: c.onPrimarySoft)),
                if (comment case final c?) Text(c, style: t.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Effort ressenti (1 → 10) et commentaire libre.
class _DoneDialog extends StatefulWidget {
  const new();

  @override
  State<_DoneDialog> createState() => _DoneDialogState();
}

class _DoneDialogState extends State<_DoneDialog> {
  double _effort = 6;
  final _comment = TextEditingController();

  static String _label(int effort) => switch (effort) {
    <= 2 => 'très facile',
    <= 4 => 'facile',
    <= 6 => 'moyen',
    <= 8 => 'difficile',
    _ => 'maximal',
  };

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effort = _effort.round();
    return AlertDialog(
      title: const Text('Bravo ! C’était comment ?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Effort ressenti : $effort/10 (${_label(effort)})'),
          Slider(
            key: const Key('effort_slider'),
            value: _effort,
            min: 1,
            max: 10,
            divisions: 9,
            label: '$effort',
            onChanged: (v) => setState(() => _effort = v),
          ),
          TextField(
            controller: _comment,
            maxLines: 2,
            decoration: const InputDecoration(
              hintText: 'Un commentaire pour ton coach ? (facultatif)',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          key: const Key('done_confirm'),
          onPressed: () => Navigator.pop(context, (effort: effort, comment: _comment.text)),
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

/// Raison d'une séance pas faite : aide le coach à adapter la suite.
class _SkipDialog extends StatefulWidget {
  const new();

  @override
  State<_SkipDialog> createState() => _SkipDialogState();
}

class _SkipDialogState extends State<_SkipDialog> {
  static const _reasons = ['Pas le temps', 'Fatigue', 'Douleur', 'Pas motivé·e'];
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Pas grave. Que s’est-il passé ?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in _reasons)
                ActionChip(label: Text(r), onPressed: () => _comment.text = r),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _comment,
            maxLines: 2,
            decoration: const InputDecoration(hintText: 'Précise si tu veux (facultatif)'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _comment.text),
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}
