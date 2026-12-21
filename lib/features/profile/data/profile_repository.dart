import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/core/session/session.dart';
import 'package:flutter_app/features/profile/domain/user_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Profil de l'utilisateur connecté (API : `/profiles/{id}`).
class ProfileRepository {
  const new(this._api, this._base);

  final ApiClient _api;
  final String _base;

  Future<UserProfile> fetchProfile() async => UserProfile.fromJson(Json.of(await _api.get(_base)));

  /// Supprime le profil et **toutes** ses données (RGPD).
  Future<void> deleteProfile() => _api.delete(_base);
}

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(ref.watch(apiClientProvider), ref.watch(profilePathProvider)),
);

final profileProvider = FutureProvider<UserProfile>(
  (ref) => ref.watch(profileRepositoryProvider).fetchProfile(),
);
