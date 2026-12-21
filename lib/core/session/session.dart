import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mémorise sur le téléphone l'identifiant du profil créé à l'inscription.
///
/// L'API n'a pas encore de comptes : ce `profile_id` (avec la clé de l'app) donne accès
/// aux données du profil.
abstract interface class ProfileIdStore {
  Future<String?> read();
  Future<void> write(String profileId);
  Future<void> clear();
}

class LocalProfileIdStore implements ProfileIdStore {
  const new();

  static const _key = 'session.profile_id';

  @override
  Future<String?> read() async => (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> write(String profileId) async {
    await (await SharedPreferences.getInstance()).setString(_key, profileId);
  }

  @override
  Future<void> clear() async {
    await (await SharedPreferences.getInstance()).remove(_key);
  }
}

final profileIdStoreProvider = Provider<ProfileIdStore>((ref) => const LocalProfileIdStore());

/// Profil de la session : `null` tant que l'inscription n'est pas faite.
class SessionNotifier extends AsyncNotifier<String?> {
  /// Profil de secours fourni au build (`PROFILE_ID` dans config/*.json) : retrouve la
  /// session si le téléphone l'a perdue (app désinstallée puis réinstallée).
  static const _fallbackProfileId = String.fromEnvironment('PROFILE_ID');

  @override
  Future<String?> build() async {
    final store = ref.read(profileIdStoreProvider);
    final stored = await store.read();
    if (stored != null || _fallbackProfileId.isEmpty) return stored;
    await store.write(_fallbackProfileId);
    return _fallbackProfileId;
  }

  Future<void> signIn(String profileId) async {
    await ref.read(profileIdStoreProvider).write(profileId);
    state = AsyncData(profileId);
  }

  Future<void> signOut() async {
    await ref.read(profileIdStoreProvider).clear();
    state = const AsyncData(null);
  }
}

final sessionProvider = AsyncNotifierProvider<SessionNotifier, String?>(SessionNotifier.new);

/// Identifiant du profil connecté. Les écrans qui l'utilisent ne sont accessibles
/// qu'après l'inscription (voir la redirection du routeur).
final profileIdProvider = Provider<String>((ref) {
  final id = ref.watch(sessionProvider).value;
  if (id == null) throw StateError('Aucun profil : inscription non terminée');
  return id;
});

/// Préfixe des routes métier : `/profiles/{id}`.
final profilePathProvider = Provider<String>((ref) => '/profiles/${ref.watch(profileIdProvider)}');
