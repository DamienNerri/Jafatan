import 'package:flutter_app/app.dart';
import 'package:flutter_app/core/session/session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// Parcours réel sur simulateur / téléphone, contre l'API locale (`docker compose up`).
///
/// Lancer : `flutter test integration_test -d <simulateur> --dart-define-from-file=config/dev.json`
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('sans profil : inscription ; avec profil : le panier ouvre la liste de courses', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: App()));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    if (await const LocalProfileIdStore().read() == null) {
      expect(find.text('Faisons connaissance'), findsOneWidget);
      await binding.takeScreenshot('inscription');
      return;
    }

    await tester.tap(find.byTooltip('Liste de courses'));
    await tester.pump(const Duration(seconds: 3));
    await binding.takeScreenshot('liste_de_courses');
    expect(find.text('Liste de courses'), findsOneWidget);
    expect(find.byType(ErrorWidget), findsNothing);
  });
}
