import 'package:flutter_app/core/date/day_time.dart';

/// Lecture typée des réponses JSON de l'API.
///
/// Une valeur absente ou du mauvais type lève une [FormatException] explicite
/// (plutôt qu'un `TypeError` sans contexte).
extension type const Json(Map<String, Object?> raw) {
  factory of(Object? value) {
    if (value is Map<String, Object?>) return Json(value);
    throw FormatException('Objet JSON attendu', value);
  }

  T _get<T>(String key) {
    final value = raw[key];
    if (value is T) return value;
    throw FormatException('Champ « $key » invalide ou manquant', raw);
  }

  String string(String key) => _get<String>(key);
  String? stringOrNull(String key) => _get<String?>(key);

  int integer(String key) => _get<num>(key).toInt();
  int? integerOrNull(String key) => _get<num?>(key)?.toInt();

  double number(String key) => _get<num>(key).toDouble();
  double? numberOrNull(String key) => _get<num?>(key)?.toDouble();

  bool boolean(String key) => _get<bool>(key);
  bool? booleanOrNull(String key) => _get<bool?>(key);

  /// Date « AAAA-MM-JJ » (sans heure, en heure locale).
  DateTime date(String key) => ApiDates.parseDate(string(key));
  DateTime? dateOrNull(String key) => switch (stringOrNull(key)) {
    final v? => ApiDates.parseDate(v),
    null => null,
  };

  /// Date-heure ISO 8601, convertie en heure locale.
  DateTime? dateTimeOrNull(String key) => switch (stringOrNull(key)) {
    final v? => DateTime.parse(v).toLocal(),
    null => null,
  };

  /// Heure « 18:30:00 ».
  DayTime? timeOrNull(String key) => switch (stringOrNull(key)) {
    final v? => DayTime.parse(v),
    null => null,
  };

  Json object(String key) => Json.of(raw[key]);
  Json? objectOrNull(String key) => raw[key] == null ? null : Json.of(raw[key]);

  List<Json> objects(String key) => [
    for (final o in _get<List<Object?>?>(key) ?? const []) Json.of(o),
  ];

  List<String> strings(String key) => [for (final s in _get<List<Object?>?>(key) ?? const []) '$s'];
}

/// Liste d'objets à la racine de `data`.
List<Json> jsonList(Object? data) {
  if (data is List<Object?>) return [for (final o in data) Json.of(o)];
  throw FormatException('Liste JSON attendue', data);
}

abstract final class ApiDates {
  /// « 2026-11-16 » → DateTime locale à minuit.
  static DateTime parseDate(String value) {
    final d = DateTime.parse(value);
    return DateTime(d.year, d.month, d.day);
  }

  /// DateTime → « 2026-11-16 ».
  static String format(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
