import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Utilitaires de dates purs (sans Flutter), partagés par toutes les fonctionnalités.
abstract final class Dates {
  /// La date sans l'heure. Construire via (année, mois, jour) évite les décalages
  /// liés aux changements d'heure.
  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Le lundi de la semaine de [d].
  static DateTime startOfWeek(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));

  static DateTime addDays(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

  /// Nombre de jours calendaires entre [from] et [to] (négatif si [to] est avant).
  static int daysBetween(DateTime from, DateTime to) => DateTime.utc(
    to.year,
    to.month,
    to.day,
  ).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

/// Libellés français (évite d'initialiser `intl` pour quelques noms de jours et de mois).
abstract final class FrenchDates {
  static const _weekdaysShort = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
  static const _weekdays = [
    'lundi',
    'mardi',
    'mercredi',
    'jeudi',
    'vendredi',
    'samedi',
    'dimanche',
  ];
  static const _months = [
    'janv.',
    'févr.',
    'mars',
    'avr.',
    'mai',
    'juin',
    'juil.',
    'août',
    'sept.',
    'oct.',
    'nov.',
    'déc.',
  ];

  static const _monthsLong = [
    'janvier',
    'février',
    'mars',
    'avril',
    'mai',
    'juin',
    'juillet',
    'août',
    'septembre',
    'octobre',
    'novembre',
    'décembre',
  ];

  static String weekdayLetter(DateTime d) => _weekdaysShort[d.weekday - 1];

  /// « mardi » pour un numéro ISO de jour (1 = lundi).
  static String weekdayName(int isoWeekday) => _weekdays[isoWeekday - 1];

  /// « mar. 17 »
  static String shortDay(DateTime d) => '${_weekdays[d.weekday - 1].substring(0, 3)}. ${d.day}';

  /// « Mercredi 11 novembre »
  static String longDate(DateTime d) {
    final weekday = _weekdays[d.weekday - 1];
    return '${weekday[0].toUpperCase()}${weekday.substring(1)} ${d.day} ${_monthsLong[d.month - 1]}';
  }

  /// « 12 oct. »
  static String axisDate(DateTime d) => '${d.day} ${month(d)}';

  /// « mardi 10 nov. »
  static String dayLabel(DateTime d) => '${_weekdays[d.weekday - 1]} ${d.day} ${month(d)}';

  static String month(DateTime d) => _months[d.month - 1];

  /// « 10/11 »
  static String shortDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

  /// « 9 – 15 nov. 2026 » ou « 30 nov. – 6 déc. 2026 »
  static String weekRange(DateTime monday) {
    final sunday = Dates.addDays(monday, 6);
    final start = monday.month == sunday.month ? '${monday.day}' : '${monday.day} ${month(monday)}';
    return '$start – ${sunday.day} ${month(sunday)} ${sunday.year}';
  }
}

/// Horloge injectable : surchargée dans les tests pour figer « aujourd'hui ».
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
