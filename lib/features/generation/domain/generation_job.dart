import 'package:flutter_app/core/api/json.dart';

/// Jours entre la génération d'une semaine de repas et son premier repas : le temps de
/// faire les courses.
const shoppingLeadDays = 3;

/// Programme concerné par une génération IA.
enum PlanArea {
  training('programme sportif', 'training-plans'),
  nutrition('plan nutritionnel', 'nutrition-plans');

  new(this.label, this.apiPath);

  final String label;

  /// Segment d'URL de l'API : `/training-plans`, `/nutrition-plans`.
  final String apiPath;
}

enum JobStatus {
  pending,
  running,
  succeeded,
  failed;

  bool get inProgress => this == pending || this == running;

  static JobStatus parse(String value) =>
      values.firstWhere((s) => s.name == value, orElse: () => failed);
}

/// Une génération lancée en tâche de fond (1 à 5 minutes côté serveur).
class GenerationJob {
  const new({
    required this.id,
    required this.area,
    required this.isNewPlan,
    required this.status,
    required this.createdAt,
    this.isMealReplacement = false,
    this.coachMessage,
    this.error,
  });

  factory fromJson(Json j) {
    final kind = j.string('kind');
    return GenerationJob(
      id: j.string('id'),
      area: kind.startsWith('training') ? PlanArea.training : PlanArea.nutrition,
      isNewPlan: kind.endsWith('_plan'),
      isMealReplacement: kind == 'meal_replacement',
      status: JobStatus.parse(j.string('status')),
      createdAt: j.dateTimeOrNull('created_at') ?? DateTime.fromMillisecondsSinceEpoch(0),
      coachMessage: j.objectOrNull('result')?.stringOrNull('coach_message'),
      error: j.stringOrNull('error'),
    );
  }

  final String id;
  final PlanArea area;

  /// Nouveau programme (`…_plan`) ou semaine suivante (`…_week`).
  final bool isNewPlan;

  /// Repas prévus refaits sans un aliment (« Je n'aime pas » depuis la liste de courses).
  final bool isMealReplacement;
  final JobStatus status;
  final DateTime createdAt;

  /// Message du coach, si la génération a réussi.
  final String? coachMessage;

  /// Message d'erreur affichable, si elle a échoué.
  final String? error;
}

/// Où en est un programme (sport ou nutrition) : de quoi décider quoi afficher sur l'accueil.
class PlanState {
  const new({
    required this.area,
    required this.planId,
    required this.lastScheduledDay,
    required this.latestJob,
  });

  final PlanArea area;

  /// Programme actif, `null` s'il n'y en a pas (jamais généré, ou terminé).
  final String? planId;

  /// Dernier jour pour lequel des séances / repas sont prévus.
  final DateTime? lastScheduledDay;

  /// Génération la plus récente pour ce programme.
  final GenerationJob? latestJob;

  bool get isGenerating => latestJob?.status.inProgress ?? false;
}
