import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/weight/data/weight_repository.dart';
import 'package:flutter_app/features/weight/presentation/weigh_in_review_providers.dart';
import 'package:flutter_app/features/weight/presentation/weight_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Saisie de la pesée du jour (bouton « Pesée »).
Future<void> showWeightEntrySheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (context) => const _WeightEntryForm(),
);

class _WeightEntryForm extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_WeightEntryForm> createState() => _WeightEntryFormState();
}

class _WeightEntryFormState extends ConsumerState<_WeightEntryForm> {
  final _controller = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = double.tryParse(_controller.text.trim().replaceAll(',', '.'));
    if (value == null || value < 20 || value > 400) {
      setState(() => _error = 'Saisis un poids entre 20 et 400 kg');
      return;
    }
    setState(() => _saving = true);
    final today = Dates.dateOnly(ref.read(clockProvider)());
    try {
      await ref.read(weightRepositoryProvider).saveWeight(today, value);
      ref
        ..invalidate(weightHistoryProvider)
        ..invalidate(weighInReviewProvider); // la pesée lance un bilan du coach
      if (mounted) Navigator.of(context).pop();
    } on Exception catch (e) {
      setState(() {
        _saving = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Pesée du jour', style: text.titleLarge),
          const SizedBox(height: 16),
          TextField(
            key: const Key('weight_input'),
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              suffixText: 'kg',
              hintText: '82,4',
              errorText: _error,
              filled: true,
              fillColor: c.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(51),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              textStyle: text.titleMedium?.copyWith(fontSize: 16),
            ),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
  }
}
