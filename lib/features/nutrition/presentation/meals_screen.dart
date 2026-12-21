import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/router/app_router.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/generation/presentation/generation_banner.dart';
import 'package:flutter_app/features/generation/presentation/generation_providers.dart';
import 'package:flutter_app/features/home/presentation/home_providers.dart';
import 'package:flutter_app/features/nutrition/data/deviation_repository.dart';
import 'package:flutter_app/features/nutrition/data/nutrition_repository.dart';
import 'package:flutter_app/features/nutrition/domain/food_deviation.dart';
import 'package:flutter_app/features/nutrition/domain/meal.dart';
import 'package:flutter_app/features/nutrition/domain/nutrition_plan.dart';
import 'package:flutter_app/features/nutrition/presentation/deviation_sheet.dart';
import 'package:flutter_app/features/nutrition/presentation/meal_text.dart';
import 'package:flutter_app/features/shopping/presentation/shopping_providers.dart';
import 'package:flutter_app/features/training/data/training_repository.dart';
import 'package:flutter_app/shared/widgets/app_error_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Repas du plan actif, de cette semaine à la fin de ce qui est déjà prévu.
final planMealsProvider = FutureProvider<List<Meal>>((ref) async {
  final plan = await ref.watch(activeNutritionPlanProvider.future);
  if (plan == null) return const [];
  final thisWeek = Dates.startOfWeek(ref.watch(clockProvider)());
  final from = plan.startDate.isAfter(thisWeek) ? plan.startDate : thisWeek;
  return await ref.watch(nutritionRepositoryProvider).fetchMeals(from: from, to: plan.endDate);
});

/// Écarts déclarés des 5 dernières semaines (et à venir).
final recentDeviationsProvider = FutureProvider<List<FoodDeviation>>((ref) {
  final today = Dates.dateOnly(ref.watch(clockProvider)());
  return ref
      .watch(deviationRepositoryProvider)
      .fetch(from: Dates.addDays(today, -35), to: Dates.addDays(today, 7));
});

/// Recharge tout ce qui dépend des repas (onglet Repas, accueil, courses).
void _refreshMeals(WidgetRef ref) => ref
  ..invalidate(planMealsProvider)
  ..invalidate(recentDeviationsProvider)
  ..invalidate(weekMealsProvider)
  ..invalidate(shoppingListProvider);

/// Onglet « Repas » : objectifs du jour, repas jour par jour, repas libre déplaçable.
class MealsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<MealsScreen> createState() => _MealsScreenState();
}

class _MealsScreenState extends ConsumerState<MealsScreen> {
  DateTime? _selected;

  /// Déclare un écart puis recharge les repas (un repas remplacé change de statut).
  Future<void> _declare({
    required DateTime date,
    MealType? mealType,
    Meal? replacedMeal,
    bool isPlanned = false,
  }) async {
    final deviation = await showDeviationSheet(
      context,
      date: date,
      mealType: mealType,
      replacedMeal: replacedMeal,
      isPlanned: isPlanned,
    );
    if (deviation != null) _refreshMeals(ref);
  }

  @override
  Widget build(BuildContext context) {
    final plan = ref.watch(activeNutritionPlanProvider);
    final meals = ref.watch(planMealsProvider);
    final today = Dates.dateOnly(ref.watch(clockProvider)());
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Repas'),
        actions: [
          IconButton(
            key: const Key('declare_deviation'),
            tooltip: 'Déclarer un écart',
            onPressed: () => _declare(date: _selected ?? today),
            icon: const Icon(Icons.fastfood_outlined),
          ),
          IconButton(
            tooltip: 'Liste de courses',
            onPressed: () => context.push(AppRoutes.shoppingList),
            icon: const Icon(Icons.shopping_cart_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => Future.wait([
          ref.refresh(activeNutritionPlanProvider.future),
          ref.read(planStatesProvider.notifier).refresh(),
        ]),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
          children: [
            const GenerationBanner(),
            switch ((plan, meals)) {
              (AsyncError(:final error), _) ||
              (_, AsyncError(:final error)) => AppErrorView(message: '$error'),
              (AsyncData(value: null), _) => Text(
                'Pas de plan nutritionnel en cours. Ton coach peut t’en préparer un depuis la '
                'carte ci-dessus.',
                style: text.bodyMedium,
              ),
              (AsyncData(value: final p?), AsyncData(value: final m)) => _content(p, m, today),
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

  Widget _content(NutritionPlan plan, List<Meal> meals, DateTime today) {
    final text = Theme.of(context).textTheme;
    if (meals.isEmpty) {
      return Text('Aucun repas prévu pour l’instant.', style: text.bodyMedium);
    }
    // Bornes calculées sans supposer d'ordre dans la liste.
    final dates = meals.map((m) => Dates.dateOnly(m.date));
    final first = dates.reduce((a, b) => a.isBefore(b) ? a : b);
    final last = dates.reduce((a, b) => a.isAfter(b) ? a : b);
    final days = [for (var d = first; !d.isAfter(last); d = Dates.addDays(d, 1)) d];
    final selected = switch (_selected) {
      final s? when days.contains(s) => s,
      _ => days.contains(today) ? today : days.first,
    };
    final dayMeals = meals.where((m) => Dates.isSameDay(m.date, selected)).toList();
    final dayDeviations = (ref.watch(recentDeviationsProvider).value ?? const [])
        .where((d) => Dates.isSameDay(d.date, selected))
        .toList();
    final freeSlots = plan.freeMealsPerWeek > 0
        ? findFreeMealSlots(meals).where((s) => Dates.isSameDay(s.date, selected)).toList()
        : const <FreeMealSlot>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (plan.startDate.isAfter(today))
          _InfoCard(
            icon: Icons.shopping_cart_outlined,
            text:
                'Ton plan commence le ${FrenchDates.dayLabel(plan.startDate)} : tu as le temps '
                'de faire les courses.',
            action: 'Voir la liste de courses',
            onAction: () => context.push(AppRoutes.shoppingList),
          ),
        _DayChips(days: days, selected: selected, onSelected: (d) => setState(() => _selected = d)),
        const SizedBox(height: 16),
        _TargetsCard(
          plan: plan,
          meals: dayMeals,
          deviations: dayDeviations,
          extraCalories: ref.watch(extraCaloriesByWeekdayProvider).value?[selected.weekday] ?? 0,
        ),
        if (plan.strategy case final strategy?)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('La stratégie de ton coach', style: text.titleSmall),
              children: [Text(strategy, style: text.bodyMedium)],
            ),
          )
        else
          const SizedBox(height: 16),
        ..._dayEntries(dayMeals, freeSlots, meals, dayDeviations, today),
        if (dayDeviations.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Écarts déclarés', style: text.titleMedium),
          for (final d in dayDeviations)
            _DeviationTile(deviation: d, onDeleted: () => _refreshMeals(ref)),
        ],
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _declare(date: selected),
          icon: const Icon(Icons.fastfood_outlined),
          label: const Text('Déclarer un écart ce jour-là'),
        ),
      ],
    );
  }

  List<Widget> _dayEntries(
    List<Meal> dayMeals,
    List<FreeMealSlot> freeSlots,
    List<Meal> allMeals,
    List<FoodDeviation> dayDeviations,
    DateTime today,
  ) {
    final entries = <(MealType, Widget)>[
      for (final meal in dayMeals)
        (
          meal.type,
          _MealTile(
            meal: meal,
            replacement: dayDeviations.where((d) => d.mealId == meal.id).firstOrNull,
            onChanged: () => _refreshMeals(ref),
            onReplaced: () => _declare(date: meal.date, replacedMeal: meal),
          ),
        ),
      for (final slot in freeSlots)
        (
          slot.type,
          _FreeMealTile(
            slot: slot,
            canMove: !slot.date.isBefore(today),
            canDeclare: !slot.date.isAfter(today),
            onMove: () => _moveFreeMeal(slot, allMeals, today),
            onDeclare: () => _declare(date: slot.date, mealType: slot.type, isPlanned: true),
          ),
        ),
    ]..sort((a, b) => a.$1.index.compareTo(b.$1.index));
    if (entries.isEmpty) {
      return [Text('Rien de prévu ce jour-là.', style: Theme.of(context).textTheme.bodySmall)];
    }
    return [for (final (_, tile) in entries) tile];
  }

  /// Choisir un autre jour pour le repas libre : le repas de ce jour-là prend sa place.
  Future<void> _moveFreeMeal(FreeMealSlot slot, List<Meal> meals, DateTime today) async {
    final messenger = ScaffoldMessenger.of(context);
    final candidates = meals
        .where(
          (m) =>
              m.type == slot.type &&
              m.status == MealStatus.planned &&
              !m.date.isBefore(today) &&
              !Dates.isSameDay(m.date, slot.date),
        )
        .toList();
    final chosen = await showModalBottomSheet<Meal>(
      context: context,
      builder: (context) => _MoveFreeMealSheet(slot: slot, candidates: candidates),
    );
    if (chosen == null) return;
    try {
      await ref.read(nutritionRepositoryProvider).moveMeal(chosen.id, slot.date);
      _refreshMeals(ref);
      setState(() => _selected = Dates.dateOnly(chosen.date));
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Repas libre déplacé au ${FrenchDates.dayLabel(chosen.date)} : '
            'la liste de courses est à jour.',
          ),
        ),
      );
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

class _DayChips extends StatelessWidget {
  const new({required this.days, required this.selected, required this.onSelected});

  final List<DateTime> days;
  final DateTime selected;
  final ValueChanged<DateTime> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final d in days)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                key: Key('meals_day_${d.month}_${d.day}'),
                label: Text(FrenchDates.shortDay(d)),
                selected: Dates.isSameDay(d, selected),
                onSelected: (_) => onSelected(d),
              ),
            ),
        ],
      ),
    );
  }
}

/// Calories et macros prévues du jour, par rapport aux objectifs du plan.
class _TargetsCard extends StatelessWidget {
  const new({
    required this.plan,
    required this.meals,
    this.deviations = const [],
    this.extraCalories = 0,
  });

  final NutritionPlan plan;
  final List<Meal> meals;
  final List<FoodDeviation> deviations;

  /// Supplément du jour (créneau fixe, ex. piscine), ajouté en glucides.
  final int extraCalories;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    double sum(double? Function(Meal) f) => meals.fold(0, (s, m) => s + (f(m) ?? 0));
    final rows = [
      ('Calories', sum((m) => m.calories.toDouble()), plan.dailyCalories + extraCalories, 'kcal'),
      ('Protéines', sum((m) => m.proteinG), plan.dailyProteinG, 'g'),
      ('Glucides', sum((m) => m.carbsG), plan.dailyCarbsG + (extraCalories / 4).round(), 'g'),
      ('Lipides', sum((m) => m.fatG), plan.dailyFatG, 'g'),
    ];
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Prévu ce jour / objectif', style: text.labelMedium),
          const SizedBox(height: 8),
          for (final (label, value, target, unit) in rows) ...[
            Row(
              children: [
                Expanded(child: Text(label, style: text.bodyMedium)),
                Text('${value.round()} / $target $unit', style: text.labelLarge),
              ],
            ),
            const SizedBox(height: 4),
            LinearProgressIndicator(
              value: target == 0 ? 0 : (value / target).clamp(0, 1).toDouble(),
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              color: c.primary,
              backgroundColor: c.background,
            ),
            const SizedBox(height: 10),
          ],
          if (deviations.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'Écarts déclarés : '
                '${deviations.any((d) => d.estimatedCalories != null) ? '≈ ${deviations.fold(0, (s, d) => s + (d.estimatedCalories ?? 0))} kcal' : 'estimation en attente'}',
                style: text.bodySmall,
              ),
            ),
          if (plan.dailyWaterMl case final water?)
            Text(
              'Eau : ${(water / 1000).toStringAsFixed(1).replaceAll('.', ',')} L par jour',
              style: text.bodySmall,
            ),
        ],
      ),
    );
  }
}

class _MealTile extends ConsumerWidget {
  const new({
    required this.meal,
    required this.onChanged,
    required this.onReplaced,
    this.replacement,
  });

  final Meal meal;

  /// Ce qui a été mangé à la place (repas « remplacé »).
  final FoodDeviation? replacement;
  final VoidCallback onChanged;

  /// « J'ai mangé autre chose » : ouvre la déclaration d'écart.
  final VoidCallback onReplaced;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final status = switch (meal.status) {
      MealStatus.eaten => 'Mangé',
      MealStatus.partiallyEaten => 'À moitié',
      MealStatus.skipped => 'Pas mangé',
      MealStatus.replaced => switch (replacement) {
        final r? => 'Remplacé par : ${r.description}',
        null => 'Remplacé',
      },
      MealStatus.planned => null,
    };
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        key: Key('meals_meal_${meal.id}'),
        contentPadding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
        leading: Icon(MealText.icon(meal.type), color: c.primary),
        title: Text(
          meal.recipe.title,
          style: meal.status == MealStatus.replaced
              ? text.titleSmall?.copyWith(decoration: TextDecoration.lineThrough)
              : text.titleSmall,
        ),
        subtitle: Text(
          [meal.type.label, '${meal.calories} kcal', ?status].join(' · '),
          style: text.bodySmall,
        ),
        onTap: () => context.push(AppRoutes.recipe(meal.recipe.id), extra: meal),
        trailing: PopupMenuButton<(MealStatus, double?)>(
          key: Key('meal_status_${meal.id}'),
          tooltip: 'Comment s’est passé ce repas ?',
          icon: Icon(
            meal.status == MealStatus.planned ? Icons.more_vert : Icons.check_circle,
            color: meal.status == MealStatus.planned ? null : c.primary,
          ),
          onSelected: (choice) async {
            if (choice.$1 == MealStatus.replaced) return onReplaced();
            final messenger = ScaffoldMessenger.of(context);
            try {
              await ref
                  .read(nutritionRepositoryProvider)
                  .setMealStatus(meal.id, choice.$1, eatenRatio: choice.$2);
              onChanged();
            } on ApiException catch (e) {
              messenger.showSnackBar(SnackBar(content: Text(e.message)));
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: (MealStatus.eaten, 1.0), child: Text('Mangé')),
            PopupMenuItem(value: (MealStatus.partiallyEaten, 0.5), child: Text('À moitié')),
            PopupMenuItem(value: (MealStatus.skipped, null), child: Text('Pas mangé')),
            PopupMenuItem(
              value: (MealStatus.replaced, null),
              child: Text('Pas fait, remplacé (bar, resto…)'),
            ),
            PopupMenuItem(value: (MealStatus.planned, null), child: Text('Remettre à prévu')),
          ],
        ),
      ),
    );
  }
}

class _FreeMealTile extends StatelessWidget {
  const new({
    required this.slot,
    required this.canMove,
    required this.canDeclare,
    required this.onMove,
    required this.onDeclare,
  });

  final FreeMealSlot slot;
  final bool canMove;
  final bool canDeclare;
  final VoidCallback onMove;
  final VoidCallback onDeclare;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Card(
      key: Key('free_meal_${slot.type.apiValue}'),
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: c.primarySoft,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.celebration_outlined, color: c.onPrimarySoft),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Repas libre · ${slot.type.label}',
                    style: text.titleSmall?.copyWith(color: c.onPrimarySoft),
                  ),
                  Text(
                    'Profite, sans culpabiliser. Dis ensuite à ton coach ce que tu as mangé : '
                    'il ajustera la suite en douceur.',
                    style: text.bodySmall,
                  ),
                  Wrap(
                    spacing: 4,
                    children: [
                      if (canDeclare)
                        TextButton(
                          key: const Key('declare_free_meal'),
                          onPressed: onDeclare,
                          child: const Text('J’ai mangé…'),
                        ),
                      if (canMove)
                        TextButton(
                          key: const Key('move_free_meal'),
                          onPressed: onMove,
                          child: const Text('Changer de jour'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MoveFreeMealSheet extends StatelessWidget {
  const new({required this.slot, required this.candidates});

  final FreeMealSlot slot;
  final List<Meal> candidates;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final type = slot.type.label.toLowerCase();
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        children: [
          Text('Quel jour pour ton repas libre ?', style: text.titleLarge),
          const SizedBox(height: 6),
          Text(
            'Le $type prévu ce jour-là passera au ${FrenchDates.dayLabel(slot.date)}',
            style: text.bodySmall,
          ),
          const SizedBox(height: 8),
          if (candidates.isEmpty)
            Text('Aucun autre jour disponible.', style: text.bodyMedium)
          else
            for (final m in candidates)
              ListTile(
                key: Key('move_to_${m.date.month}_${m.date.day}'),
                contentPadding: EdgeInsets.zero,
                title: Text(FrenchDates.dayLabel(m.date)),
                subtitle: Text('${slot.type.label} prévu : ${m.recipe.title}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(context, m),
              ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const new({required this.icon, required this.text, this.action, this.onAction});

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.primarySoft, borderRadius: BorderRadius.circular(16)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: c.onPrimarySoft),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: t.bodyMedium),
                if (action case final label?)
                  TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: onAction,
                    child: Text(label),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviationTile extends ConsumerWidget {
  const new({required this.deviation, required this.onDeleted});

  final FoodDeviation deviation;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final d = deviation;
    return Card(
      key: Key('deviation_${d.id}'),
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.fastfood_outlined, color: c.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d.description, style: text.titleSmall),
                  Text(
                    [
                      d.category.label,
                      ?d.mealType?.label,
                      if (d.estimatedCalories case final kcal?) '≈ $kcal kcal',
                    ].join(' · '),
                    style: text.bodySmall,
                  ),
                  if (d.aiAdjustment case final advice?) ...[
                    const SizedBox(height: 6),
                    Text(advice, style: text.bodyMedium),
                  ],
                ],
              ),
            ),
            IconButton(
              tooltip: 'Supprimer cet écart',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  await ref.read(deviationRepositoryProvider).delete(d.id);
                  onDeleted();
                } on ApiException catch (e) {
                  messenger.showSnackBar(SnackBar(content: Text(e.message)));
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
