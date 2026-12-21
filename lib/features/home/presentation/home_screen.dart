import 'package:flutter_app/features/generation/presentation/generation_banner.dart';
import 'package:flutter_app/features/generation/presentation/generation_providers.dart';
import 'package:flutter_app/features/home/presentation/home_providers.dart';
import 'package:flutter_app/features/home/presentation/widgets/day_planning_section.dart';
import 'package:flutter_app/features/home/presentation/widgets/home_header.dart';
import 'package:flutter_app/features/profile/data/profile_repository.dart';
import 'package:flutter_app/features/weight/presentation/weigh_in_reminder.dart';
import 'package:flutter_app/features/weight/presentation/weigh_in_review_card.dart';
import 'package:flutter_app/features/weight/presentation/weigh_in_review_providers.dart';
import 'package:flutter_app/features/weight/presentation/weight_chart_card.dart';
import 'package:flutter_app/features/weight/presentation/weight_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Écran d'accueil (maquette Figma « 01 – Accueil ») : salutation, planning du jour, suivi du poids.
class HomeScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: () => Future.wait([
          ref.refresh(profileProvider.future),
          ref.refresh(weekSessionsProvider.future),
          ref.refresh(weekMealsProvider.future),
          ref.read(planStatesProvider.notifier).refresh(),
          ref.refresh(weightHistoryProvider.future),
          ref.refresh(weighInReviewProvider.future),
        ]),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
          children: const [
            HomeHeader(),
            SizedBox(height: 24),
            WeighInReminder(),
            WeighInReviewCard(),
            GenerationBanner(),
            DayPlanningSection(),
            SizedBox(height: 24),
            WeightChartCard(),
          ],
        ),
      ),
    );
  }
}
