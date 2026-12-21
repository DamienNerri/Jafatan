import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/features/generation/domain/generation_job.dart';
import 'package:flutter_app/features/onboarding/domain/onboarding_draft.dart';

/// Étapes de création du compte, dans l'ordre.
enum SubmitStep {
  profile('Création du profil'),
  weight('Poids de départ'),
  equipment('Matériel'),
  recurring('Créneaux fixes'),
  training('Lancement du programme sportif'),
  nutrition('Lancement du plan nutritionnel');

  new(this.label);

  final String label;
}

/// Envoie l'inscription à l'API étape par étape (parcours « Onboarding » du guide de l'API).
///
/// Reprend là où il s'est arrêté : après une erreur, un nouvel appel à [submit] ne refait
/// pas les étapes déjà réussies (pas de profil ni de matériel en double).
class OnboardingSubmitter {
  new(this._api);

  final ApiClient _api;

  String? profileId;
  bool _weightDone = false;
  int _equipmentDone = 0;
  int _recurringDone = 0;
  final Set<PlanArea> _generated = {};

  /// Renvoie le `profile_id` créé. [onStep] signale l'étape en cours.
  Future<String> submit(
    OnboardingDraft draft, {
    required DateTime now,
    void Function(SubmitStep step)? onStep,
  }) async {
    if (profileId == null) {
      onStep?.call(SubmitStep.profile);
      profileId = Json.of(await _api.post('/profiles', draft.toProfileJson(now))).string('id');
    }
    final base = '/profiles/$profileId';

    if (!_weightDone && draft.currentWeightKg != null) {
      onStep?.call(SubmitStep.weight);
      try {
        await _api.post('$base/weights', {
          'measured_on': ApiDates.format(now),
          'weight_kg': draft.currentWeightKg,
          'note': 'Poids de départ',
        });
      } on ApiException catch (e) {
        if (!e.isConflict) rethrow; // déjà enregistrée lors d'un essai précédent
      }
      _weightDone = true;
    }

    if (_equipmentDone < draft.equipment.length) onStep?.call(SubmitStep.equipment);
    for (; _equipmentDone < draft.equipment.length; _equipmentDone++) {
      await _api.post('$base/equipment', draft.equipment[_equipmentDone].toJson());
    }

    if (_recurringDone < draft.recurringActivities.length) onStep?.call(SubmitStep.recurring);
    for (; _recurringDone < draft.recurringActivities.length; _recurringDone++) {
      await _api.post(
        '$base/recurring-activities',
        draft.recurringActivities[_recurringDone].toJson(),
      );
    }

    // Lancées seulement une fois tout le profil enregistré. Elles tournent en parallèle côté
    // serveur (1 à 5 min) : l'accueil affiche leur avancement. Le sport commence aujourd'hui,
    // les repas dans [shoppingLeadDays] jours, le temps de faire les courses.
    for (final (area, step) in [
      (PlanArea.training, SubmitStep.training),
      (PlanArea.nutrition, SubmitStep.nutrition),
    ]) {
      if (_generated.contains(area)) continue;
      onStep?.call(step);
      try {
        final start = area == PlanArea.nutrition ? Dates.addDays(now, shoppingLeadDays) : now;
        await _api.post('$base/${area.apiPath}/generate', {'start_date': ApiDates.format(start)});
      } on ApiException catch (e) {
        if (!e.isConflict) rethrow; // une génération est déjà en cours : rien à relancer
      }
      _generated.add(area);
    }
    return profileId!;
  }
}
