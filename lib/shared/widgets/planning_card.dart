import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Une info de la carte : icône 13 px + texte (« 610 kcal », « 20 min »).
typedef PlanningInfo = ({IconData icon, String label});

/// Composant Figma « Carte planning » : un élément du planning du jour (repas ou séance).
/// Variante [highlighted] = « Séance » (fond vert). Un appui ouvre le détail.
class PlanningCard extends StatelessWidget {
  const new({
    required this.icon,
    required this.overline,
    required this.title,
    required this.onTap,
    this.infos = const [],
    this.highlighted = false,
    super.key,
  });

  final IconData icon;

  /// Ligne du dessus : « 12:30 · Déjeuner ».
  final String overline;
  final String title;
  final List<PlanningInfo> infos;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final background = highlighted ? c.primary : c.surface;
    final strong = highlighted ? c.onPrimary : c.text;
    final soft = highlighted ? c.onPrimary.withValues(alpha: 0.82) : c.textSecondary;

    return Material(
      color: background,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: highlighted ? c.onPrimary.withValues(alpha: 0.18) : c.background,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 22, color: highlighted ? c.onPrimary : c.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(overline, style: text.labelMedium?.copyWith(color: soft)),
                    const SizedBox(height: 2),
                    Text(title, style: text.titleMedium?.copyWith(color: strong)),
                    if (infos.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 10,
                        children: [
                          for (final info in infos)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(info.icon, size: 13, color: soft),
                                const SizedBox(width: 4),
                                Text(info.label, style: text.bodySmall?.copyWith(color: soft)),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(Icons.chevron_right, size: 18, color: highlighted ? c.onPrimary : c.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
