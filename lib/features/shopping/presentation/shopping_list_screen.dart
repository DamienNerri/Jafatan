import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/date/weekday.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/generation/domain/generation_job.dart';
import 'package:flutter_app/features/generation/presentation/generation_providers.dart';
import 'package:flutter_app/features/nutrition/domain/recipe.dart';
import 'package:flutter_app/features/shopping/data/shopping_repository.dart';
import 'package:flutter_app/features/shopping/domain/shopping_email.dart';
import 'package:flutter_app/features/shopping/domain/shopping_list.dart';
import 'package:flutter_app/features/shopping/domain/shopping_settings.dart';
import 'package:flutter_app/features/shopping/presentation/shopping_providers.dart';
import 'package:flutter_app/shared/widgets/app_error_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Liste de courses de la période (par défaut « du mardi au mardi »), organisée par rayon,
/// envoyable par mail.
class ShoppingListScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(shoppingSettingsProvider);
    final list = ref.watch(shoppingListProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Liste de courses')),
      body: switch (settings) {
        AsyncError(:final error) => Center(child: AppErrorView(message: '$error')),
        AsyncData(value: final s) => ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          children: [
            _PeriodCard(settings: s),
            const _ReplacingNotice(),
            const SizedBox(height: 24),
            switch (list) {
              AsyncData(:final value) => _ListContent(list: value),
              AsyncError(:final error) => AppErrorView(message: '$error'),
              _ => const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
            },
          ],
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
      bottomNavigationBar: switch ((settings, list)) {
        (AsyncData(), AsyncData(value: final l)) when !l.isEmpty => _SendBar(list: l),
        _ => null,
      },
    );
  }
}

/// Période, jour de courses, durée et destinataire.
class _PeriodCard extends ConsumerWidget {
  const new({required this.settings});

  final ShoppingSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final period = ref.watch(shoppingPeriodProvider).value;
    final notifier = ref.read(shoppingSettingsProvider.notifier);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('PÉRIODE', style: text.labelSmall?.copyWith(letterSpacing: 0.9)),
          const SizedBox(height: 6),
          if (period != null)
            InkWell(
              key: const Key('period_picker'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => _pickPeriod(context, ref, period),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Du ${FrenchDates.dayLabel(period.start)} '
                          'au ${FrenchDates.dayLabel(period.end)}',
                          style: text.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          settings.fromAfternoon
                              ? 'Du goûter du ${FrenchDates.shortDay(period.start)} au '
                                    'déjeuner du ${FrenchDates.shortDay(period.end)}'
                              : 'Repas du ${FrenchDates.shortDay(period.start)} au '
                                    '${FrenchDates.shortDay(Dates.addDays(period.end, -1))} inclus',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.edit_calendar_outlined, color: c.primary),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: Text('Courses l’après-midi', style: text.labelMedium)),
              Switch(
                key: const Key('from_afternoon'),
                value: settings.fromAfternoon,
                onChanged: (v) => notifier.change(settings.copyWith(fromAfternoon: v)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('Jour des courses', style: text.labelMedium),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final day in Weekday.values)
                _DayChip(
                  day: day,
                  selected: day == settings.shoppingDay,
                  onTap: () => notifier.change(settings.copyWith(shoppingDay: day)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: Text('Nombre de jours', style: text.labelMedium)),
              IconButton.filledTonal(
                tooltip: 'Un jour de moins',
                onPressed: settings.days > ShoppingSettings.minDays
                    ? () => notifier.change(settings.copyWith(days: settings.days - 1))
                    : null,
                icon: const Icon(Icons.remove),
              ),
              SizedBox(
                width: 72,
                child: Text(
                  '${settings.days} jour${settings.days > 1 ? 's' : ''}',
                  key: const Key('days_value'),
                  textAlign: TextAlign.center,
                  style: text.titleMedium,
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Un jour de plus',
                onPressed: settings.days < ShoppingSettings.maxDays
                    ? () => notifier.change(settings.copyWith(days: settings.days + 1))
                    : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.mail_outline, size: 18, color: c.textSecondary),
              const SizedBox(width: 8),
              Expanded(child: Text('La liste est envoyée à ta sœur.', style: text.bodySmall)),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickPeriod(BuildContext context, WidgetRef ref, ShoppingPeriod current) async {
    final today = Dates.dateOnly(ref.read(clockProvider)());
    final picked = await showDateRangePicker(
      context: context,
      firstDate: Dates.addDays(today, -7),
      lastDate: Dates.addDays(today, 90),
      initialDateRange: DateTimeRange(start: current.start, end: Dates.addDays(current.end, -1)),
      helpText: 'Repas à couvrir',
      saveText: 'Valider',
    );
    if (picked == null) return;
    // Le calendrier donne un dernier jour inclus ; la période garde une fin exclue.
    ref.read(customPeriodProvider.notifier).period = (
      start: Dates.dateOnly(picked.start),
      end: Dates.addDays(picked.end, 1),
    );
  }
}

class _DayChip extends StatelessWidget {
  const new({required this.day, required this.selected, required this.onTap});

  final Weekday day;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final name = FrenchDates.weekdayName(day.isoNumber);
    return Semantics(
      label: name,
      selected: selected,
      button: true,
      excludeSemantics: true,
      child: Material(
        color: selected ? c.primary : c.background,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('shopping_day_${day.name}'),
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Center(
              child: Text(
                name[0].toUpperCase(),
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(color: selected ? c.onPrimary : c.textSecondary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ListContent extends ConsumerWidget {
  const new({required this.list});

  final ShoppingList list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final inStock = ref.watch(inStockProvider);

    if (list.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'Aucun repas prévu sur cette période. Les repas sont ajoutés chaque semaine '
          'par ton coach.',
          textAlign: TextAlign.center,
          style: text.bodySmall,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('À acheter', style: text.titleLarge)),
            Text(
              '${list.recipeCount} recette${list.recipeCount > 1 ? 's' : ''}',
              style: text.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text('Coche ce que tu as déjà : ce ne sera pas envoyé.', style: text.bodySmall),
        for (final MapEntry(key: aisle, value: items) in list.byAisle.entries) ...[
          const SizedBox(height: 20),
          _AisleHeader(aisle: aisle, count: items.length),
          for (final item in items)
            _ItemRow(
              item: item,
              inStock: inStock.contains(item.key),
              onChanged: () => ref.read(inStockProvider.notifier).toggle(item.key),
              onDislike: () => _confirmDislike(context, ref, item, list.period),
            ),
        ],
      ],
    );
  }
}

/// « Je n'aime pas » : confirme, puis lance le remplacement des repas concernés.
Future<void> _confirmDislike(
  BuildContext context,
  WidgetRef ref,
  ShoppingItem item,
  ShoppingPeriod period,
) async {
  final recipes = item.usedIn;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Tu n’aimes pas « ${item.name} » ?'),
      content: Text(
        'Ton coach ne le proposera plus et refera '
        '${recipes.length > 1 ? 'les repas prévus' : 'le repas prévu'} qui en '
        '${recipes.length > 1 ? 'contiennent' : 'contient'} : ${recipes.join(', ')}.\n\n'
        'La liste de courses se mettra à jour toute seule (1 à 5 minutes).',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
        FilledButton(
          key: const Key('confirm_dislike'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Remplacer'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final error = await ref.read(planStatesProvider.notifier).replaceMealsWithout(item.name, period);
  messenger.showSnackBar(
    SnackBar(content: Text(error ?? 'C’est noté : ton coach remplace les repas concernés.')),
  );
}

/// Bandeau affiché pendant le remplacement des repas (« Je n'aime pas »).
class _ReplacingNotice extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nutrition = ref
        .watch(planStatesProvider)
        .value
        ?.where((s) => s.area == PlanArea.nutrition)
        .firstOrNull;
    final job = nutrition?.latestJob;
    if (!(nutrition?.isGenerating ?? false) || !(job?.isMealReplacement ?? false)) {
      return const SizedBox.shrink();
    }
    final c = AppColors.of(context);
    return Container(
      key: const Key('replacing_notice'),
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.primarySoft, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Ton coach remplace les repas concernés. La liste se mettra à jour toute seule.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.onPrimarySoft),
            ),
          ),
        ],
      ),
    );
  }
}

class _AisleHeader extends StatelessWidget {
  const new({required this.aisle, required this.count});

  final GroceryAisle aisle;
  final int count;

  static IconData _icon(GroceryAisle aisle) => switch (aisle) {
    GroceryAisle.fruitsVegetables => Icons.eco_outlined,
    GroceryAisle.bakery => Icons.bakery_dining_outlined,
    GroceryAisle.meatFish => Icons.set_meal_outlined,
    GroceryAisle.dairyEggs => Icons.egg_outlined,
    GroceryAisle.grocery => Icons.rice_bowl_outlined,
    GroceryAisle.sweetGrocery => Icons.cookie_outlined,
    GroceryAisle.oilsSpices => Icons.water_drop_outlined,
    GroceryAisle.frozen => Icons.ac_unit,
    GroceryAisle.drinks => Icons.local_drink_outlined,
    GroceryAisle.other => Icons.shopping_basket_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: c.primarySoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(_icon(aisle), size: 18, color: c.onPrimarySoft),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(aisle.label, style: text.titleMedium)),
          Text('$count', style: text.labelMedium),
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const new({
    required this.item,
    required this.inStock,
    required this.onChanged,
    required this.onDislike,
  });

  final ShoppingItem item;
  final bool inStock;
  final VoidCallback onChanged;
  final VoidCallback onDislike;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final struck = inStock
        ? TextStyle(decoration: TextDecoration.lineThrough, color: c.textMuted)
        : null;
    return InkWell(
      onTap: onChanged,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.border)),
        ),
        child: Row(
          children: [
            Checkbox(
              value: inStock,
              onChanged: (_) => onChanged(),
              activeColor: c.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
              side: BorderSide(color: c.textMuted, width: 1.5),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name, style: text.bodyMedium?.merge(struck)),
                  if (item.details case final details?)
                    Text(details, style: text.bodySmall?.merge(struck)),
                  if (item.purchaseHint case final hint?)
                    Text(
                      'À acheter : $hint',
                      style: text.bodySmall?.copyWith(color: c.primary).merge(struck),
                    ),
                ],
              ),
            ),
            Text(
              item.quantityLabel,
              style: text.labelLarge
                  ?.copyWith(
                    color: c.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )
                  .merge(struck),
            ),
            PopupMenuButton<void>(
              key: Key('item_menu_${item.key}'),
              tooltip: 'Options pour ${item.name}',
              icon: Icon(Icons.more_vert, size: 20, color: c.textMuted),
              itemBuilder: (_) => [
                PopupMenuItem(
                  onTap: onDislike,
                  child: const ListTile(
                    leading: Icon(Icons.thumb_down_alt_outlined),
                    title: Text('Je n’aime pas'),
                    subtitle: Text('Remplacer les repas concernés'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SendBar extends ConsumerStatefulWidget {
  const new({required this.list});

  final ShoppingList list;

  @override
  ConsumerState<_SendBar> createState() => _SendBarState();
}

class _SendBarState extends ConsumerState<_SendBar> {
  bool _sending = false;

  Future<void> _send() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    try {
      await ref
          .read(shoppingRepositoryProvider)
          .sendByEmail(
            subject: ShoppingEmail.subject(widget.list),
            text: ShoppingEmail.body(widget.list, excludedKeys: ref.read(inStockProvider)),
          );
      messenger.showSnackBar(const SnackBar(content: Text('Liste envoyée à ta sœur')));
    } on ApiException catch (e) {
      // Les erreurs d'envoi du serveur commencent déjà par « Envoi impossible ».
      final message = e.message.startsWith('Envoi impossible')
          ? e.message
          : 'Envoi impossible : ${e.message}';
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.background,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
          child: FilledButton.icon(
            key: const Key('send_mail'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(51),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              textStyle: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 16),
            ),
            icon: _sending
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary),
                  )
                : const Icon(Icons.send_outlined),
            label: Text(_sending ? 'Envoi…' : 'Envoyer à ma sœur'),
            onPressed: _sending ? null : _send,
          ),
        ),
      ),
    );
  }
}
