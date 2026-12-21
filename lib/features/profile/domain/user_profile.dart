import 'package:flutter_app/core/api/json.dart';

/// Profil de l'utilisateur connecté (ce que l'accueil en utilise).
class UserProfile {
  const new({
    required this.id,
    required this.firstName,
    this.targetWeightKg,
    this.healthDataConsentAt,
  });

  factory fromJson(Json j) => UserProfile(
    id: j.string('id'),
    firstName: j.string('first_name'),
    targetWeightKg: j.numberOrNull('target_weight_kg'),
    healthDataConsentAt: j.dateTimeOrNull('health_data_consent_at'),
  );

  final String id;
  final String firstName;

  /// Poids visé, s'il a été renseigné.
  final double? targetWeightKg;

  /// Date du consentement au traitement des données de santé (`null` = pas de consentement).
  final DateTime? healthDataConsentAt;

  String get initial => firstName.isEmpty ? '?' : firstName[0].toUpperCase();

  /// Part du chemin parcourue de [startKg] à l'objectif (0 à 1), selon [currentKg].
  /// `null` sans objectif.
  double? progress({required double startKg, required double currentKg}) {
    final target = targetWeightKg;
    if (target == null) return null;
    final total = startKg - target;
    if (total == 0) return 1;
    return ((startKg - currentKg) / total).clamp(0, 1).toDouble();
  }
}
