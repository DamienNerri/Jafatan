import 'dart:async';

import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/features/generation/presentation/generation_providers.dart';
import 'package:flutter_app/features/home/presentation/home_providers.dart';
import 'package:flutter_app/features/training/data/training_repository.dart';
import 'package:flutter_app/features/weight/data/weight_repository.dart';
import 'package:flutter_app/features/weight/domain/weigh_in_review.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Dernier bilan de pesée, suivi jusqu'à sa fin ; les séances sont alors rechargées.
/// `null` : aucun bilan, ou bilan fermé par l'utilisateur.
class WeighInReviewNotifier extends AsyncNotifier<WeighInReview?> {
  Timer? _timer;
  String? _dismissedId;

  @override
  Future<WeighInReview?> build() async {
    ref.onDispose(() => _timer?.cancel());
    final review = await ref.watch(weightRepositoryProvider).fetchLatestReview();
    _schedulePoll(review);
    return review?.id == _dismissedId ? null : review;
  }

  void _schedulePoll(WeighInReview? review) {
    _timer?.cancel();
    if (review == null || !review.status.inProgress) return;
    _timer = Timer(ref.read(generationPollIntervalProvider), _poll);
  }

  Future<void> _poll() async {
    final WeighInReview? next;
    try {
      next = await ref.read(weightRepositoryProvider).fetchLatestReview();
    } on ApiException {
      if (ref.mounted) _schedulePoll(state.value); // réseau coupé : on réessaie
      return;
    }
    if (!ref.mounted) return;
    state = AsyncData(next);
    if (next != null && !next.status.inProgress) _reloadSessions();
    _schedulePoll(next);
  }

  /// Remet les séances d'avant le bilan. Renvoie un message d'erreur affichable.
  Future<String?> undo(String reviewId) async {
    try {
      final review = await ref.read(weightRepositoryProvider).undoReview(reviewId);
      if (!ref.mounted) return null;
      state = AsyncData(review);
      _reloadSessions();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  void dismiss() {
    _dismissedId = state.value?.id;
    state = const AsyncData(null);
  }

  void _reloadSessions() => ref
    ..invalidate(weekSessionsProvider)
    ..invalidate(activeTrainingPlanProvider);
}

final weighInReviewProvider = AsyncNotifierProvider<WeighInReviewNotifier, WeighInReview?>(
  WeighInReviewNotifier.new,
);
