import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Composant Figma « Tab bar » : 4 onglets, l'onglet actif en vert.
class AppTabBar extends StatelessWidget {
  const new({required this.currentIndex, required this.onTap, super.key});

  final int currentIndex;
  final ValueChanged<int> onTap;

  static const List<({IconData icon, String label})> tabs = [
    (icon: Icons.home_outlined, label: 'Accueil'),
    (icon: Icons.fitness_center, label: 'Sport'),
    (icon: Icons.restaurant, label: 'Repas'),
    (icon: Icons.person_outline, label: 'Profil'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final label = Theme.of(context).textTheme.labelSmall;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.background,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Row(
            children: [
              for (final (index, tab) in tabs.indexed)
                Expanded(
                  child: Semantics(
                    selected: index == currentIndex,
                    button: true,
                    child: InkResponse(
                      onTap: () => onTap(index),
                      radius: 32,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              tab.icon,
                              size: 24,
                              color: index == currentIndex ? c.primary : c.textMuted,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tab.label,
                              style: index == currentIndex
                                  ? label?.copyWith(color: c.primary, fontWeight: FontWeight.w600)
                                  : label,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
