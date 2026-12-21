import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/session/session.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/profile/data/profile_repository.dart';
import 'package:flutter_app/shared/widgets/app_error_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Onglet « Profil » (provisoire) : identité, déconnexion et suppression du compte.
class ProfileScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final profile = ref.watch(profileProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: switch (profile) {
        AsyncError(:final error) => Center(child: AppErrorView(message: '$error')),
        AsyncData(value: final p) => ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: c.primarySoft,
                  child: Text(p.initial, style: text.titleLarge?.copyWith(color: c.primary)),
                ),
                const SizedBox(width: 16),
                Expanded(child: Text(p.firstName, style: text.headlineSmall)),
              ],
            ),
            const SizedBox(height: 24),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.health_and_safety_outlined),
              title: const Text('Données de santé'),
              subtitle: Text(
                p.healthDataConsentAt == null
                    ? 'Non transmises au coach (pas de consentement)'
                    : 'Transmises au coach avec ton accord',
              ),
            ),
            const Divider(height: 32),
            OutlinedButton.icon(
              icon: const Icon(Icons.logout),
              label: const Text('Se déconnecter de ce profil'),
              onPressed: () => _confirm(
                context,
                title: 'Se déconnecter ?',
                body:
                    'Tes données restent sur le serveur, mais sans compte, ce téléphone ne '
                    'pourra plus y accéder.',
                action: 'Se déconnecter',
                onConfirm: () => ref.read(sessionProvider.notifier).signOut(),
              ),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
              icon: const Icon(Icons.delete_forever_outlined),
              label: const Text('Supprimer mon compte et mes données'),
              onPressed: () => _confirm(
                context,
                title: 'Supprimer ton compte ?',
                body:
                    'Profil, pesées, programmes, repas et recettes seront définitivement '
                    'effacés.',
                action: 'Supprimer',
                onConfirm: () async {
                  await ref.read(profileRepositoryProvider).deleteProfile();
                  await ref.read(sessionProvider.notifier).signOut();
                },
              ),
            ),
          ],
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Future<void> _confirm(
    BuildContext context, {
    required String title,
    required String body,
    required String action,
    required Future<void> Function() onConfirm,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await onConfirm();
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}
