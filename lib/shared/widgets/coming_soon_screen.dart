import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Écran provisoire pour les onglets pas encore développés.
class ComingSoonScreen extends StatelessWidget {
  const new({required this.title, required this.icon, super.key});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: c.textMuted),
              const SizedBox(height: 12),
              Text(title, style: text.titleLarge),
              const SizedBox(height: 4),
              Text('Bientôt disponible', style: text.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}
