import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/nutrition/data/deviation_repository.dart';
import 'package:flutter_app/features/nutrition/domain/food_deviation.dart';
import 'package:flutter_app/features/nutrition/domain/meal.dart';
import 'package:flutter_app/features/nutrition/presentation/meal_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Déclarer un écart (repas libre, restaurant, apéro…) : le coach IA estime les calories
/// et propose un ajustement doux. Renvoie l'écart enregistré, ou `null` si annulé.
///
/// [replacedMeal] : repas prévu remplacé par ce que l'utilisateur a mangé.
/// [isPlanned] : repas libre prévu par le plan.
Future<FoodDeviation?> showDeviationSheet(
  BuildContext context, {
  required DateTime date,
  MealType? mealType,
  Meal? replacedMeal,
  bool isPlanned = false,
}) => showModalBottomSheet<FoodDeviation>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _DeviationSheet(
    date: date,
    mealType: replacedMeal?.type ?? mealType,
    replacedMeal: replacedMeal,
    isPlanned: isPlanned,
  ),
);

class _DeviationSheet extends ConsumerStatefulWidget {
  const new({
    required this.date,
    required this.mealType,
    required this.replacedMeal,
    required this.isPlanned,
  });

  final DateTime date;
  final MealType? mealType;
  final Meal? replacedMeal;
  final bool isPlanned;

  @override
  ConsumerState<_DeviationSheet> createState() => _DeviationSheetState();
}

class _DeviationSheetState extends ConsumerState<_DeviationSheet> {
  final _description = TextEditingController();
  DeviationCategory _category = DeviationCategory.fastFood;
  late MealType? _mealType = widget.mealType;
  late DeviationTrigger? _trigger = widget.isPlanned ? DeviationTrigger.planned : null;
  bool _sending = false;
  String? _error;
  FoodDeviation? _result;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_description.text.trim().isEmpty) {
      return setState(() => _error = 'Dis à ton coach ce que tu as mangé.');
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(deviationRepositoryProvider)
          .declare(
            date: widget.date,
            category: _category,
            description: _description.text,
            mealType: _mealType,
            trigger: _trigger,
            isPlanned: widget.isPlanned || _trigger == DeviationTrigger.planned,
            replacedMealId: widget.replacedMeal?.id,
          );
      setState(() {
        _sending = false;
        _result = result;
      });
    } on ApiException catch (e) {
      setState(() {
        _sending = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final result = _result;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.isPlanned
                  ? 'Ton repas libre'
                  : widget.replacedMeal != null
                  ? 'Tu as mangé autre chose'
                  : 'Déclarer un écart',
              style: text.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              [
                FrenchDates.dayLabel(widget.date),
                if (widget.replacedMeal case final m?) 'à la place de « ${m.recipe.title} »',
              ].join(' · '),
              style: text.bodySmall,
            ),
            const SizedBox(height: 16),
            if (result != null)
              _AnalysisResult(deviation: result)
            else if (_sending)
              const _Analysing()
            else
              ..._form(text),
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              Text(error, key: const Key('deviation_error'), style: text.bodyMedium),
            ],
            const SizedBox(height: 16),
            if (result != null)
              FilledButton(
                key: const Key('deviation_close'),
                onPressed: () => Navigator.pop(context, result),
                child: const Text('Merci, compris'),
              )
            else
              FilledButton(
                key: const Key('deviation_submit'),
                onPressed: _sending ? null : _submit,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: const Text('Envoyer à mon coach'),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _form(TextTheme text) => [
    Text('Qu’as-tu mangé ?', style: text.titleSmall),
    const SizedBox(height: 8),
    TextField(
      key: const Key('deviation_description'),
      controller: _description,
      autofocus: true,
      maxLines: 3,
      minLines: 2,
      maxLength: 500,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(
        hintText: 'Menu Whopper, grande frite, Coca…',
        filled: true,
        fillColor: AppColors.of(context).surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    ),
    Text(
      'Plus tu es précis (taille, boisson, dessert), meilleure est l’estimation.',
      style: text.bodySmall,
    ),
    const SizedBox(height: 16),
    Text('C’était…', style: text.titleSmall),
    const SizedBox(height: 8),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final c in DeviationCategory.values)
          ChoiceChip(
            key: Key('dev_cat_${c.apiValue}'),
            label: Text(c.label),
            selected: c == _category,
            onSelected: (_) => setState(() => _category = c),
          ),
      ],
    ),
    const SizedBox(height: 16),
    Text('À quel moment ?', style: text.titleSmall),
    const SizedBox(height: 8),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final t in MealType.values)
          ChoiceChip(
            label: Text(t.label),
            selected: t == _mealType,
            onSelected: (on) => setState(() => _mealType = on ? t : null),
          ),
      ],
    ),
    const SizedBox(height: 16),
    Text('Le contexte (facultatif)', style: text.titleSmall),
    const SizedBox(height: 8),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final t in DeviationTrigger.values)
          ChoiceChip(
            label: Text(t.label),
            selected: t == _trigger,
            onSelected: (on) => setState(() => _trigger = on ? t : null),
          ),
      ],
    ),
  ];
}

class _Analysing extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Column(
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 16),
        Text(
          'Ton coach analyse ton repas… (quelques secondes)',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    ),
  );
}

class _AnalysisResult extends StatelessWidget {
  const new({required this.deviation});

  final FoodDeviation deviation;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final kcal = deviation.estimatedCalories;
    final macros = MealText.macros(
      proteinG: deviation.estimatedProteinG,
      carbsG: deviation.estimatedCarbsG,
      fatG: deviation.estimatedFatG,
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: c.primarySoft, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (kcal != null) ...[
            Text('≈ $kcal kcal', key: const Key('deviation_kcal'), style: text.headlineSmall),
            if (macros != null) Text(macros, style: text.bodySmall),
            const SizedBox(height: 12),
          ],
          Text(
            deviation.aiAdjustment ??
                'C’est noté. Ton coach n’a pas pu estimer ce repas cette fois, mais il en '
                    'tiendra compte pour préparer la suite.',
            style: text.bodyMedium,
          ),
        ],
      ),
    );
  }
}
