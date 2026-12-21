import 'package:flutter_app/core/date/weekday.dart';
import 'package:flutter_app/features/shopping/domain/shopping_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Réglages de la liste de courses, gardés sur le téléphone (pas besoin d'API).
abstract interface class ShoppingSettingsRepository {
  Future<ShoppingSettings> load();
  Future<void> save(ShoppingSettings settings);
}

class LocalShoppingSettingsRepository implements ShoppingSettingsRepository {
  const new();

  static const _dayKey = 'shopping.day';
  static const _daysKey = 'shopping.days';
  static const _afternoonKey = 'shopping.from_afternoon';

  @override
  Future<ShoppingSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final iso = prefs.getInt(_dayKey);
    final days = prefs.getInt(_daysKey);
    return ShoppingSettings(
      shoppingDay: iso != null && iso >= 1 && iso <= 7 ? Weekday.values[iso - 1] : Weekday.tuesday,
      days: days != null && days >= ShoppingSettings.minDays && days <= ShoppingSettings.maxDays
          ? days
          : 7,
      fromAfternoon: prefs.getBool(_afternoonKey) ?? true,
    );
  }

  @override
  Future<void> save(ShoppingSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_dayKey, settings.shoppingDay.isoNumber);
    await prefs.setInt(_daysKey, settings.days);
    await prefs.setBool(_afternoonKey, settings.fromAfternoon);
  }
}

final shoppingSettingsRepositoryProvider = Provider<ShoppingSettingsRepository>(
  (ref) => const LocalShoppingSettingsRepository(),
);
