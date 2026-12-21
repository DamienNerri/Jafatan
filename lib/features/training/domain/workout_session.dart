import 'package:flutter_app/core/api/json.dart';

/// Phase d'un exercice : la séance s'affiche en trois blocs, dans cet ordre.
enum ExercisePhase {
  warmup('warmup', 'Échauffement'),
  main('main', 'Séance'),
  cooldown('cooldown', 'Retour au calme');

  new(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static ExercisePhase parse(String? value) =>
      values.firstWhere((p) => p.apiValue == value, orElse: () => main);
}

enum Intensity {
  low('low', 'Douce'),
  moderate('moderate', 'Modérée'),
  high('high', 'Intense');

  new(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static Intensity parse(String value) =>
      values.firstWhere((i) => i.apiValue == value, orElse: () => moderate);
}

enum SessionStatus {
  planned('planned'),
  done('done'),
  skipped('skipped');

  new(this.apiValue);

  final String apiValue;

  static SessionStatus parse(String value) =>
      values.firstWhere((s) => s.apiValue == value, orElse: () => planned);
}

/// Un exercice prévu par le coach.
///
/// Quand [sets] est renseigné, [reps], [duration] et [distanceM] sont **par série** :
/// `sets: 4, distanceM: 50` = 4 × 50 m.
class Exercise {
  const new({
    required this.name,
    this.phase = ExercisePhase.main,
    this.equipment,
    this.notes,
    this.sets,
    this.reps,
    this.weightKg,
    this.duration,
    this.distanceM,
    this.rest,
    this.speedKmh,
    this.inclinePct,
    this.resistanceLevel,
    this.raw = const {},
  });

  factory fromJson(Json j) => Exercise(
    name: j.string('name'),
    phase: ExercisePhase.parse(j.stringOrNull('phase')),
    equipment: j.stringOrNull('equipment'),
    notes: j.stringOrNull('notes'),
    sets: j.integerOrNull('sets'),
    reps: j.integerOrNull('reps'),
    weightKg: j.numberOrNull('weight_kg'),
    duration: _seconds(j.integerOrNull('duration_seconds')),
    distanceM: j.integerOrNull('distance_m'),
    rest: _seconds(j.integerOrNull('rest_seconds')),
    speedKmh: j.numberOrNull('speed_kmh'),
    inclinePct: j.numberOrNull('incline_pct'),
    resistanceLevel: j.integerOrNull('resistance_level'),
    raw: j.raw,
  );

  final String name;
  final ExercisePhase phase;
  final String? equipment;
  final String? notes;
  final int? sets;
  final int? reps;
  final double? weightKg;
  final Duration? duration;
  final int? distanceM;
  final Duration? rest;
  final double? speedKmh;
  final double? inclinePct;
  final int? resistanceLevel;

  /// JSON reçu, renvoyé tel quel (avec les champs `done_*`) lors du retour de séance.
  final Map<String, Object?> raw;

  static Duration? _seconds(int? s) => s == null ? null : Duration(seconds: s);
}

/// Une séance datée du programme sportif.
class WorkoutSession {
  new({
    required this.id,
    required this.date,
    required this.title,
    required this.activity,
    required this.duration,
    required this.intensity,
    required List<Exercise> exercises,
    this.status = SessionStatus.planned,
    this.recurringActivityId,
    this.instructions,
    this.estimatedCalories,
    this.perceivedEffort,
    this.feedback,
  }) : exercises = List.unmodifiable(exercises);

  factory fromJson(Json j) => WorkoutSession(
    id: j.string('id'),
    date: j.date('scheduled_on'),
    title: j.string('title'),
    activity: j.string('activity'),
    duration: Duration(minutes: j.integer('duration_minutes')),
    intensity: Intensity.parse(j.string('intensity')),
    exercises: [for (final e in j.objects('exercises')) Exercise.fromJson(e)],
    status: SessionStatus.parse(j.string('status')),
    recurringActivityId: j.stringOrNull('recurring_activity_id'),
    instructions: j.stringOrNull('instructions'),
    estimatedCalories: j.integerOrNull('estimated_calories'),
    perceivedEffort: j.integerOrNull('perceived_effort'),
    feedback: j.stringOrNull('feedback'),
  );

  final String id;
  final DateTime date;
  final String title;

  /// « Natation », « Renforcement »…
  final String activity;
  final Duration duration;
  final Intensity intensity;
  final List<Exercise> exercises;
  final SessionStatus status;

  /// Non nul : séance issue d'un créneau fixe (badge « créneau fixe »).
  final String? recurringActivityId;
  final String? instructions;
  final int? estimatedCalories;

  /// Retour de l'utilisateur : effort ressenti (1 très facile → 10 maximal) et commentaire.
  final int? perceivedEffort;
  final String? feedback;

  /// Exercices de la phase, dans l'ordre reçu.
  List<Exercise> phase(ExercisePhase phase) =>
      exercises.where((e) => e.phase == phase).toList(growable: false);
}
