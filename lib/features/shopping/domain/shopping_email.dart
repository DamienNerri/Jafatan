import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/features/shopping/domain/shopping_list.dart';

/// Texte du mail de la liste de courses (texte brut, lisible dans n'importe quelle messagerie).
abstract final class ShoppingEmail {
  /// « Liste de courses du mardi 17 nov. au mardi 24 nov. »
  static String subject(ShoppingList list) =>
      'Liste de courses du ${FrenchDates.dayLabel(list.period.start)} '
      'au ${FrenchDates.dayLabel(list.period.end)}';

  /// Corps du mail, organisé par rayon. Les articles de [excludedKeys] (déjà en stock) sont omis.
  static String body(ShoppingList list, {Set<String> excludedKeys = const {}}) {
    final lastDay = Dates.addDays(list.period.end, -1);
    final buffer = StringBuffer()
      ..writeln(
        list.fromAfternoon
            ? 'Du goûter du ${FrenchDates.dayLabel(list.period.start)} '
                  'au déjeuner du ${FrenchDates.dayLabel(list.period.end)}.'
            : 'Repas du ${FrenchDates.dayLabel(list.period.start)} '
                  'au ${FrenchDates.dayLabel(lastDay)} inclus.',
      );
    for (final MapEntry(key: aisle, value: items) in list.byAisle.entries) {
      final toBuy = items.where((i) => !excludedKeys.contains(i.key)).toList();
      if (toBuy.isEmpty) continue;
      buffer
        ..writeln()
        ..writeln(aisle.label.toUpperCase());
      for (final item in toBuy) {
        final details = item.details;
        buffer.writeln(
          '- ${item.name}${details == null ? '' : ' ($details)'} : ${item.quantityLabel}'
          '${item.purchaseHint == null ? '' : ' → ${item.purchaseHint}'}',
        );
      }
    }
    return buffer.toString().trimRight();
  }
}
