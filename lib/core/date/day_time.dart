/// Heure de la journée (sans date), par exemple 07:30. Pur Dart, sans Flutter.
class DayTime implements Comparable<DayTime> {
  const new(this.hour, [this.minute = 0])
    : assert(hour >= 0 && hour < 24, 'hour entre 0 et 23'),
      assert(minute >= 0 && minute < 60, 'minute entre 0 et 59');

  /// Lit « HH:mm » (format de l'API).
  factory parse(String value) {
    final parts = value.split(':');
    return DayTime(int.parse(parts[0]), int.parse(parts[1]));
  }

  final int hour;
  final int minute;

  int get minutesOfDay => hour * 60 + minute;

  /// « 07:30 »
  String get label => '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  @override
  int compareTo(DayTime other) => minutesOfDay.compareTo(other.minutesOfDay);

  @override
  String toString() => label;
}
