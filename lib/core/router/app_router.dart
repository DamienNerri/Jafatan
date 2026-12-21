import 'package:flutter_app/core/session/session.dart';
import 'package:flutter_app/features/home/presentation/home_screen.dart';
import 'package:flutter_app/features/nutrition/domain/meal.dart';
import 'package:flutter_app/features/nutrition/presentation/meals_screen.dart';
import 'package:flutter_app/features/nutrition/presentation/recipe_screen.dart';
import 'package:flutter_app/features/onboarding/presentation/onboarding_screen.dart';
import 'package:flutter_app/features/profile/presentation/profile_screen.dart';
import 'package:flutter_app/features/shopping/presentation/shopping_list_screen.dart';
import 'package:flutter_app/features/training/presentation/sport_screen.dart';
import 'package:flutter_app/shared/widgets/app_tab_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Chemins des écrans, centralisés pour éviter les chaînes en dur.
abstract final class AppRoutes {
  static const home = '/';
  static const sport = '/sport';
  static const meals = '/repas';
  static const profile = '/profil';
  static const onboarding = '/bienvenue';

  static const shoppingList = '/courses';

  static String recipe(String id) => '/recette/$id';
}

/// Configuration de la navigation (go_router), exposée par Riverpod.
/// Les 4 onglets gardent chacun leur pile d'écrans (StatefulShellRoute).
/// Sans profil (inscription pas faite, ou déconnexion), tout mène à l'inscription.
final routerProvider = Provider<GoRouter>((ref) {
  final signedIn = ValueNotifier<bool>(ref.read(sessionProvider).value != null);
  ref
    ..listen(sessionProvider, (_, next) => signedIn.value = next.value != null)
    ..onDispose(signedIn.dispose);

  return GoRouter(
    refreshListenable: signedIn,
    redirect: (context, state) {
      final onOnboarding = state.matchedLocation == AppRoutes.onboarding;
      if (!signedIn.value) return onOnboarding ? null : AppRoutes.onboarding;
      return onOnboarding ? AppRoutes.home : null;
    },
    routes: [
      GoRoute(path: AppRoutes.onboarding, builder: (context, state) => const OnboardingScreen()),
      // Écrans de détail, ouverts par-dessus l'onglet en cours (retour sur cet onglet).
      GoRoute(
        path: AppRoutes.shoppingList,
        builder: (context, state) => const ShoppingListScreen(),
      ),
      GoRoute(
        path: '/recette/:id',
        builder: (context, state) => RecipeScreen(
          recipeId: state.pathParameters['id']!,
          meal: state.extra is Meal ? state.extra! as Meal : null,
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => Scaffold(
          body: shell,
          bottomNavigationBar: AppTabBar(
            currentIndex: shell.currentIndex,
            onTap: (index) => shell.goBranch(index, initialLocation: index == shell.currentIndex),
          ),
        ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: AppRoutes.home, builder: (context, state) => const HomeScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: AppRoutes.sport, builder: (context, state) => const SportScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: AppRoutes.meals, builder: (context, state) => const MealsScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: AppRoutes.profile, builder: (context, state) => const ProfileScreen()),
            ],
          ),
        ],
      ),
    ],
  );
});
