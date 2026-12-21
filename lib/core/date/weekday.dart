/// Jours de la semaine, alignés sur [DateTime.weekday] (lundi = 1, dimanche = 7).
enum Weekday {
  monday,
  tuesday,
  wednesday,
  thursday,
  friday,
  saturday,
  sunday;

  /// Numéro ISO du jour (1 à 7), compatible avec [DateTime.weekday].
  int get isoNumber => index + 1;

  static Weekday fromDate(DateTime date) => Weekday.values[date.weekday - 1];
}
