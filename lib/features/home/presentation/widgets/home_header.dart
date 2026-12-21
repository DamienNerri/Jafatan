import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/router/app_router.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/profile/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// En-tête : date du jour, salutation et avatar (initiale du prénom).
class HomeHeader extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final today = ref.watch(clockProvider)();
    final profile = ref.watch(profileProvider).value;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                FrenchDates.longDate(today),
                style: text.labelLarge?.copyWith(
                  color: c.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                profile == null ? 'Bonjour 👋' : 'Bonjour ${profile.firstName} 👋',
                style: text.headlineSmall,
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Liste de courses',
          onPressed: () => context.push(AppRoutes.shoppingList),
          style: IconButton.styleFrom(
            backgroundColor: c.surface,
            foregroundColor: c.text,
            fixedSize: const Size(44, 44),
          ),
          icon: const Icon(Icons.shopping_cart_outlined, size: 22),
        ),
        const SizedBox(width: 8),
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c.primarySoft, shape: BoxShape.circle),
          child: Text(profile?.initial ?? '', style: text.titleLarge?.copyWith(color: c.primary)),
        ),
      ],
    );
  }
}
