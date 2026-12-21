import 'dart:async';

import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/features/generation/data/generation_repository.dart';
import 'package:flutter_app/features/generation/domain/generation_job.dart';
import 'package:flutter_app/features/home/presentation/home_providers.dart';
import 'package:flutter_app/features/nutrition/data/nutrition_repository.dart';
import 'package:flutter_app/features/shopping/data/shopping_repository.dart';
import 'package:flutter_app/features/shopping/domain/shopping_list.dart';
import 'package:flutter_app/features/shopping/presentation/shopping_providers.dart';
import 'package:flutter_app/features/training/data/training_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Délai entre deux interrogations pendant une génération (l'API conseille 3 à 5 s).
final generationPollIntervalProvider = Provider<Duration>((ref) => const Duration(seconds: 4));

/// État des programmes sport et nutrition, rafraîchi automatiquement pendant une génération.
///
/// Quand une génération se termine, les séances, repas et courses sont rechargés, et le
/// message du coach est gardé dans [coachMessages] jusqu'à ce que l'utilisateur le ferme.
class PlanStatesNotifier extends AsyncNotifier<List<PlanState>> {
  Timer? _timer;

  /// Messages du coach des générations terminées pendant cette session, par programme.
  final Map<PlanArea, String> coachMessages = {};

  @override
  Future<List<PlanState>> build() async {
    ref.onDispose(() => _timer?.cancel());
    final states = await _fetch();
    _schedulePoll(states);
    return states;
  }

  Future<List<PlanState>> _fetch() => ref
      .read(generationRepositoryProvider)
      .fetchPlanStates(Dates.dateOnly(ref.read(clockProvider)()));

  void _schedulePoll(List<PlanState> states) {
    _timer?.cancel();
    if (!states.any((s) => s.isGenerating)) return;
    _timer = Timer(ref.read(generationPollIntervalProvider), _poll);
  }

  Future<void> _poll() async {
    final previous = state.value ?? const <PlanState>[];
    final List<PlanState> next;
    try {
      next = await _fetch();
    } on ApiException {
      // Réseau momentanément coupé : on réessaie au prochain tour.
      _schedulePoll(previous);
      return;
    }
    var finished = false;
    for (final s in next) {
      final before = previous.where((p) => p.area == s.area).firstOrNull;
      if ((before?.isGenerating ?? false) && !s.isGenerating) {
        finished = true;
        if (s.latestJob?.coachMessage case final message?
            when s.latestJob!.status == JobStatus.succeeded) {
          coachMessages[s.area] = message;
        }
      }
    }
    if (finished) {
      ref
        ..invalidate(weekSessionsProvider)
        ..invalidate(weekMealsProvider)
        ..invalidate(shoppingListProvider)
        ..invalidate(activeTrainingPlanProvider)
        ..invalidate(activeNutritionPlanProvider);
    }
    state = AsyncData(next);
    _schedulePoll(next);
  }

  /// Lance un nouveau programme, ou la semaine suivante si un programme est actif.
  /// Renvoie un message d'erreur affichable, ou `null` si la génération a démarré.
  Future<String?> generate(PlanArea area, {bool newPlan = false}) async {
    final current = state.value?.where((s) => s.area == area).firstOrNull;
    final planId = current?.planId;
    final repository = ref.read(generationRepositoryProvider);
    try {
      if (newPlan || planId == null) {
        final today = Dates.dateOnly(ref.read(clockProvider)());
        await repository.generatePlan(
          area,
          // Laisse le temps de faire les courses avant le premier repas.
          startDate: area == PlanArea.nutrition ? Dates.addDays(today, shoppingLeadDays) : today,
        );
      } else {
        await repository.generateNextWeek(area, planId);
      }
    } on ApiException catch (e) {
      return e.message;
    }
    coachMessages.remove(area);
    await refresh();
    return null;
  }

  /// « Je n'aime pas [food] » : refait les repas prévus de [period] qui en contiennent.
  /// Repas et courses sont rechargés à la fin. Renvoie un message d'erreur affichable.
  Future<String?> replaceMealsWithout(String food, ShoppingPeriod period) async {
    try {
      await ref.read(shoppingRepositoryProvider).dislikeFood(food, period);
    } on ApiException catch (e) {
      return e.message;
    }
    coachMessages.remove(PlanArea.nutrition);
    await refresh();
    return null;
  }

  void dismissMessage(PlanArea area) {
    coachMessages.remove(area);
    // Nouvelle liste : un état identique ne notifierait pas l'écran.
    if (state.value case final value?) state = AsyncData([...value]);
  }

  Future<void> refresh() async {
    final previous = state.value;
    try {
      final next = await _fetch();
      state = AsyncData(next);
      _schedulePoll(next);
    } on ApiException catch (e, stack) {
      state = previous != null ? AsyncData(previous) : AsyncError(e, stack);
    }
  }
}

final planStatesProvider = AsyncNotifierProvider<PlanStatesNotifier, List<PlanState>>(
  PlanStatesNotifier.new,
);
