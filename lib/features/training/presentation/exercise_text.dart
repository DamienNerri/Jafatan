import 'package:flutter_app/core/format/french_format.dart';
import 'package:flutter_app/features/training/domain/workout_session.dart';
import 'package:material_ui/material_ui.dart';

/// Textes et icônes d'affichage des séances, réutilisables par tous les écrans.
abstract final class ExerciseText {
  /// Icône selon l'activité, reconnue par mots-clés (le libellé est libre côté IA).
  static IconData activityIcon(String activity) {
    final a = activity.toLowerCase();
    bool has(List<String> words) => words.any(a.contains);
    if (has(['nata', 'piscine', 'nage', 'crawl'])) return Icons.pool;
    if (has(['course', 'running', 'footing', 'jogging', 'fractionn', 'tapis'])) {
      return Icons.directions_run;
    }
    if (has(['vélo', 'velo', 'cycl', 'spinning'])) return Icons.directions_bike;
    if (has(['marche', 'rando'])) return Icons.directions_walk;
    if (has(['yoga', 'étirement', 'etirement', 'mobilité', 'pilates'])) {
      return Icons.self_improvement;
    }
    if (has(['muscu', 'renfo', 'force', 'circuit', 'haltère', 'poids'])) {
      return Icons.fitness_center;
    }
    return Icons.sports;
  }

  /// Ce qu'il faut faire, sur une ligne : « 3 × 10 · 12 kg · récup 60 s »,
  /// « 8 × 50 m · récup 30 s », « 5 min · 5,5 km/h · 2 % ».
  static String describe(Exercise e) {
    final sets = e.sets;
    final amount = [
      if (e.reps != null) '${e.reps}',
      if (e.duration case final d?) FrenchFormat.duration(d),
      if (e.distanceM case final m?) _distance(m),
    ].join(' · ');
    final volume = switch ((sets, amount.isEmpty)) {
      (final s?, false) => '$s × $amount',
      (final s?, true) => '$s série${s > 1 ? 's' : ''}',
      (null, _) => amount,
    };
    return [
      if (volume.isNotEmpty) volume,
      if (e.weightKg case final w?) '${FrenchFormat.number(w)} kg',
      if (e.speedKmh case final s?) '${FrenchFormat.number(s)} km/h',
      if (e.inclinePct case final i?) '${FrenchFormat.number(i)} %',
      if (e.resistanceLevel case final r?) 'niveau $r',
      if (e.rest case final r? when r > Duration.zero) 'récup ${FrenchFormat.duration(r)}',
    ].join(' · ');
  }

  static String _distance(int meters) => meters >= 1000 && meters % 100 == 0
      ? '${FrenchFormat.number(meters / 1000)} km'
      : '$meters m';
}
