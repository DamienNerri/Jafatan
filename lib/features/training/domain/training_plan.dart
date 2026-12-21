import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/features/training/domain/workout_session.dart';

/// Programme sportif actif, avec toutes ses séances.
class TrainingPlan {
  new({
    required this.id,
    required this.title,
    required this.objective,
    required this.startDate,
    required this.endDate,
    required this.sessionsPerWeek,
    required this.weighInEveryDays,
    required List<WorkoutSession> sessions,
    this.strategy,
  }) : sessions = List.unmodifiable(sessions);

  factory fromJson(Json j) => TrainingPlan(
    id: j.string('id'),
    title: j.string('title'),
    objective: j.string('objective'),
    strategy: j.stringOrNull('strategy'),
    startDate: j.date('start_date'),
    endDate: j.date('end_date'),
    sessionsPerWeek: j.integer('sessions_per_week'),
    weighInEveryDays: j.integer('weigh_in_every_days'),
    sessions: [for (final s in j.objects('sessions')) WorkoutSession.fromJson(s)]
      ..sort((a, b) => a.date.compareTo(b.date)),
  );

  final String id;
  final String title;
  final String objective;

  /// Logique de progression expliquée par le coach.
  final String? strategy;
  final DateTime startDate;
  final DateTime endDate;
  final int sessionsPerWeek;

  /// Rythme de pesée conseillé.
  final int weighInEveryDays;
  final List<WorkoutSession> sessions;
}
