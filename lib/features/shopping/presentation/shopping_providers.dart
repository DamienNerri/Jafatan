import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/features/shopping/data/shopping_repository.dart';
import 'package:flutter_app/features/shopping/data/shopping_settings_repository.dart';
import 'package:flutter_app/features/shopping/domain/shopping_list.dart';
import 'package:flutter_app/features/shopping/domain/shopping_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Réglages enregistrés (jour de courses, durée).
class ShoppingSettingsNotifier extends AsyncNotifier<ShoppingSettings> {
  @override
  Future<ShoppingSettings> build() => ref.read(shoppingSettingsRepositoryProvider).load();

  Future<void> change(ShoppingSettings settings) async {
    state = AsyncData(settings);
    // Changer le jour ou la durée revient à la période par défaut.
    ref.read(customPeriodProvider.notifier).reset();
    await ref.read(shoppingSettingsRepositoryProvider).save(settings);
  }
}

final shoppingSettingsProvider = AsyncNotifierProvider<ShoppingSettingsNotifier, ShoppingSettings>(
  ShoppingSettingsNotifier.new,
);

/// Période choisie à la main avec le calendrier ; `null` = période par défaut des réglages.
class CustomPeriodNotifier extends Notifier<ShoppingPeriod?> {
  @override
  ShoppingPeriod? build() => null;

  // ignore: avoid_setters_without_getters, la lecture passe par le provider (état).
  set period(ShoppingPeriod value) => state = value;

  void reset() => state = null;
}

final customPeriodProvider = NotifierProvider<CustomPeriodNotifier, ShoppingPeriod?>(
  CustomPeriodNotifier.new,
);

/// Période affichée : celle choisie à la main, sinon la prochaine selon les réglages.
final shoppingPeriodProvider = FutureProvider<ShoppingPeriod>((ref) async {
  final custom = ref.watch(customPeriodProvider);
  if (custom != null) return custom;
  final settings = await ref.watch(shoppingSettingsProvider.future);
  return settings.nextPeriod(ref.watch(clockProvider)());
});

/// Liste de courses de la période, calculée par l'API (repas prévus, parts, rayons).
final shoppingListProvider = FutureProvider<ShoppingList>((ref) async {
  final period = await ref.watch(shoppingPeriodProvider.future);
  final settings = await ref.watch(shoppingSettingsProvider.future);
  return await ref
      .watch(shoppingRepositoryProvider)
      .fetchList(period, fromAfternoon: settings.fromAfternoon);
});

/// Articles cochés « déjà en stock » : ils restent visibles mais ne partent pas dans le mail.
class InStockNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    ref.watch(shoppingPeriodProvider); // on repart de zéro quand la période change
    return const {};
  }

  void toggle(String key) =>
      state = state.contains(key) ? ({...state}..remove(key)) : {...state, key};
}

final inStockProvider = NotifierProvider<InStockNotifier, Set<String>>(InStockNotifier.new);
