/// Formatage des nombres à la française (virgule décimale), sans dépendance à `intl`.
abstract final class FrenchFormat {
  /// 13 ; 8,5 ; 0,5
  static String number(double v) =>
      (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1)).replaceAll('.', ',');

  /// « 45 s », « 10 min », « 1 min 30 »
  static String duration(Duration d) {
    if (d.inMinutes == 0) return '${d.inSeconds} s';
    final seconds = d.inSeconds % 60;
    return seconds == 0 ? '${d.inMinutes} min' : '${d.inMinutes} min $seconds';
  }
}
