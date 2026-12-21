import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Adresse de l'API et clé de l'application, passées au lancement :
///
/// ```sh
/// flutter run --dart-define-from-file=config/dev.json
/// ```
///
/// `config/dev.json` est ignoré par git (modèle : `config/dev.example.json`).
class ApiConfig {
  const new({required this.baseUrl, required this.apiKey});

  /// Valeurs de `--dart-define`. Sans `API_BASE_URL`, l'API locale : `localhost` (simulateur
  /// iOS, web, desktop) ou `10.0.2.2` (émulateur Android, qui voit la machine sous cette adresse).
  factory fromEnvironment() {
    const url = String.fromEnvironment('API_BASE_URL');
    const key = String.fromEnvironment('API_KEY');
    return ApiConfig(
      baseUrl: url.isNotEmpty
          ? url
          : !kIsWeb && defaultTargetPlatform == TargetPlatform.android
          ? 'http://10.0.2.2:8000'
          : 'http://localhost:8000',
      apiKey: key,
    );
  }

  final String baseUrl;

  /// Identifie l'application (en-tête `X-API-Key`), pas l'utilisateur.
  final String apiKey;
}

final apiConfigProvider = Provider<ApiConfig>((ref) => ApiConfig.fromEnvironment());
