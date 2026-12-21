import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/features/generation/domain/generation_job.dart';

/// Séance adaptée par le coach : « Squat : 10 → 8 reps ».
class SessionAdjustment {
  const new({required this.date, required this.title, required this.lines, this.reason});

  factory fromJson(Json j) => SessionAdjustment(
    date: j.date('scheduled_on'),
    title: j.string('title'),
    lines: j.strings('lines'),
    reason: j.stringOrNull('reason'),
  );

  final DateTime date;
  final String title;
  final List<String> lines;
  final String? reason;
}

/// Bilan lancé par une pesée : le coach relit les séances et adapte les suivantes.
class WeighInReview {
  const new({
    required this.id,
    required this.status,
    required this.date,
    this.message,
    this.adjustments = const [],
    this.undone = false,
    this.error,
  });

  factory fromJson(Json j) {
    final result = j.objectOrNull('result');
    return WeighInReview(
      id: j.string('id'),
      status: JobStatus.parse(j.string('status')),
      date: j.object('params').date('measured_on'),
      message: result?.stringOrNull('coach_message'),
      adjustments: [
        for (final c in result?.objects('changes') ?? const <Json>[]) SessionAdjustment.fromJson(c),
      ],
      undone: result?.booleanOrNull('undone') ?? false,
      error: j.stringOrNull('error'),
    );
  }

  final String id;
  final JobStatus status;

  /// Jour de la pesée.
  final DateTime date;
  final String? message;
  final List<SessionAdjustment> adjustments;

  /// Séances remises comme avant le bilan.
  final bool undone;
  final String? error;
}
