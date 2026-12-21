import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/date/weekday.dart';
import 'package:flutter_app/features/shopping/domain/shopping_list.dart';

/// Réglages de la liste de courses : jour des courses et nombre de jours couverts.
/// (Le destinataire du mail est fixé sur le serveur, voir `MailSender`.)
class ShoppingSettings {
  const new({this.shoppingDay = Weekday.tuesday, this.days = 7, this.fromAfternoon = true})
    : assert(days >= minDays && days <= maxDays, 'days hors limites');

  static const minDays = 1;
  static const maxDays = 14;

  final Weekday shoppingDay;

  /// Nombre de jours de repas couverts (7 = « du mardi au mardi »).
  final int days;

  /// Courses faites ou livrées l'après-midi : la période va du goûter du premier jour au
  /// déjeuner du dernier. Sinon, elle compte des jours entiers.
  final bool fromAfternoon;

  /// Prochaine période : du prochain jour de courses (aujourd'hui compris) pour [days] jours.
  ShoppingPeriod nextPeriod(DateTime today) {
    final day = Dates.dateOnly(today);
    final start = Dates.addDays(day, (shoppingDay.isoNumber - day.weekday) % DateTime.daysPerWeek);
    return (start: start, end: Dates.addDays(start, days));
  }

  ShoppingSettings copyWith({Weekday? shoppingDay, int? days, bool? fromAfternoon}) =>
      ShoppingSettings(
        shoppingDay: shoppingDay ?? this.shoppingDay,
        days: days ?? this.days,
        fromAfternoon: fromAfternoon ?? this.fromAfternoon,
      );
}
