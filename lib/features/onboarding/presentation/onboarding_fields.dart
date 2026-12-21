import 'package:flutter/services.dart';
import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/onboarding/domain/profile_choices.dart';
import 'package:material_ui/material_ui.dart';

/// Champs de saisie réutilisés par les écrans de l'inscription.

/// Libellé d'une question, au-dessus de son champ.
class FieldLabel extends StatelessWidget {
  const new(this.text, {this.hint, super.key});

  final String text;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: t.titleSmall),
          if (hint case final h?) Text(h, style: t.bodySmall),
        ],
      ),
    );
  }
}

InputDecoration fieldDecoration(
  BuildContext context, {
  String? hint,
  String? suffix,
  String? error,
}) {
  final c = AppColors.of(context);
  return InputDecoration(
    hintText: hint,
    suffixText: suffix,
    errorText: error,
    filled: true,
    fillColor: c.surface,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    ),
  );
}

/// Choix unique parmi des valeurs de l'API, en pastilles.
class ChoiceField<T extends ApiChoice> extends StatelessWidget {
  const new({
    required this.values,
    required this.selected,
    required this.onChanged,
    this.keyPrefix,
    super.key,
  });

  final List<T> values;
  final T? selected;
  final ValueChanged<T> onChanged;

  /// Préfixe des clés de test : `<prefix>_<apiValue>`.
  final String? keyPrefix;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final v in values)
          ChoiceChip(
            key: keyPrefix == null ? null : Key('${keyPrefix}_${v.apiValue}'),
            label: Text(v.label),
            selected: v == selected,
            onSelected: (_) => onChanged(v),
          ),
      ],
    );
  }
}

/// Nombre décimal (« 82,5 »), virgule ou point acceptés.
class NumberField extends StatefulWidget {
  const new({
    required this.value,
    required this.onChanged,
    this.suffix,
    this.hint,
    this.error,
    this.decimal = true,
    this.fieldKey,
    super.key,
  });

  final double? value;
  final ValueChanged<double?> onChanged;
  final String? suffix;
  final String? hint;
  final String? error;
  final bool decimal;
  final Key? fieldKey;

  @override
  State<NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<NumberField> {
  late final _controller = TextEditingController(
    text: widget.value == null ? '' : _format(widget.value!),
  );

  static String _format(double v) =>
      (v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v').replaceAll('.', ',');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: widget.fieldKey,
      controller: _controller,
      keyboardType: TextInputType.numberWithOptions(decimal: widget.decimal),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(widget.decimal ? '[0-9.,]' : '[0-9]')),
      ],
      decoration: fieldDecoration(
        context,
        hint: widget.hint,
        suffix: widget.suffix,
        error: widget.error,
      ),
      onChanged: (text) => widget.onChanged(double.tryParse(text.trim().replaceAll(',', '.'))),
    );
  }
}

/// Liste libre de mots (allergies, activités aimées…) : saisie + pastilles supprimables.
class TagsField extends StatefulWidget {
  const new({required this.values, required this.onChanged, this.hint, this.fieldKey, super.key});

  final List<String> values;
  final ValueChanged<List<String>> onChanged;
  final String? hint;
  final Key? fieldKey;

  @override
  State<TagsField> createState() => _TagsFieldState();
}

class _TagsFieldState extends State<TagsField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    if (!widget.values.any((v) => v.toLowerCase() == value.toLowerCase())) {
      widget.onChanged([...widget.values, value]);
    }
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: widget.fieldKey,
          controller: _controller,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _add(),
          decoration: fieldDecoration(context, hint: widget.hint).copyWith(
            suffixIcon: IconButton(
              tooltip: 'Ajouter',
              onPressed: _add,
              icon: const Icon(Icons.add),
            ),
          ),
        ),
        if (widget.values.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final v in widget.values)
                InputChip(
                  label: Text(v),
                  onDeleted: () => widget.onChanged([...widget.values]..remove(v)),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Entier réglable avec − et + (« 3 repas par jour »).
class StepperField extends StatelessWidget {
  const new({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.label,
    this.step = 1,
    super.key,
  });

  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;
  final String Function(int) label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton.filledTonal(
          tooltip: 'Moins',
          onPressed: value - step >= min ? () => onChanged(value - step) : null,
          icon: const Icon(Icons.remove),
        ),
        Expanded(
          child: Text(
            label(value),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        IconButton.filledTonal(
          tooltip: 'Plus',
          onPressed: value + step <= max ? () => onChanged(value + step) : null,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}

/// Sélection de jours de la semaine (1 = lundi … 7 = dimanche).
class WeekdaysField extends StatelessWidget {
  const new({required this.selected, required this.onChanged, super.key});

  final Set<int> selected;
  final ValueChanged<Set<int>> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (var day = 1; day <= 7; day++)
          FilterChip(
            key: Key('weekday_$day'),
            label: Text(FrenchDates.weekdayName(day).substring(0, 3)),
            selected: selected.contains(day),
            onSelected: (on) => onChanged(on ? {...selected, day} : ({...selected}..remove(day))),
          ),
      ],
    );
  }
}
