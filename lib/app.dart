import 'package:flutter_app/core/router/app_router.dart';
import 'package:flutter_app/core/session/session.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Racine de l'application : thème et navigation.
///
/// La session (profil enregistré sur le téléphone) est lue avant de créer le routeur,
/// pour ouvrir directement l'accueil ou l'inscription.
class App extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(sessionProvider).isLoading) {
      return MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: const Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }
    return MaterialApp.router(
      title: 'Build your Future',
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
