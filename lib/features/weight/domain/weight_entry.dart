import 'package:flutter_app/core/api/json.dart';

/// Une pesée.
class WeightEntry {
  const new({required this.date, required this.weightKg, this.id})
    : assert(weightKg > 0, 'weightKg doit être > 0');

  factory fromJson(Json j) =>
      WeightEntry(id: j.string('id'), date: j.date('measured_on'), weightKg: j.number('weight_kg'));

  /// `null` tant que la pesée n'est pas enregistrée.
  final String? id;
  final DateTime date;
  final double weightKg;
}
