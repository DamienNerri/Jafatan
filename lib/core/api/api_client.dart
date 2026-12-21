import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_app/core/api/api_config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

/// Erreur renvoyée par l'API (ou réseau injoignable).
///
/// [message] est toujours affichable : le texte français du serveur quand il en fournit un
/// (404, 409, 429, 502, 503), sinon un message générique.
class ApiException implements Exception {
  const new({required this.message, this.statusCode, this.code, this.fieldErrors = const {}});

  /// `null` si le serveur n'a pas pu être joint.
  final int? statusCode;

  /// `error_code` de l'API : `HTTP_404`, `VALIDATION_ERROR`…
  final String? code;
  final String message;

  /// Erreurs de validation (422) par champ : `{"height_cm": "Input should be…"}`.
  final Map<String, String> fieldErrors;

  bool get isConflict => statusCode == 409;
  bool get isNotFound => statusCode == 404;

  @override
  String toString() => message;
}

/// Client de l'API BuildYourFuture : ajoute `X-API-Key`, décode l'enveloppe
/// `{success, message, data}` et convertit les erreurs en [ApiException].
class ApiClient {
  new({required this.config, http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final ApiConfig config;
  final http.Client _http;

  static const _timeout = Duration(seconds: 30);

  /// Messages affichables tels quels (rédigés en français par le serveur).
  static const _readableStatuses = {404, 409, 429, 502, 503};

  Future<Object?> get(String path, {Map<String, String?> query = const {}}) =>
      _send('GET', path, query: query);

  Future<Object?> post(String path, [Object? body]) => _send('POST', path, body: body ?? const {});

  Future<Object?> patch(String path, Object body) => _send('PATCH', path, body: body);

  Future<Object?> delete(String path) => _send('DELETE', path);

  Future<Object?> _send(
    String method,
    String path, {
    Map<String, String?> query = const {},
    Object? body,
  }) async {
    final params = {for (final MapEntry(:key, :value) in query.entries) key: ?value};
    final uri = Uri.parse('${config.baseUrl}$path')
        .replace(queryParameters: params.isEmpty ? null : params);
    final request = http.Request(method, uri)
      ..headers['X-API-Key'] = config.apiKey
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      request
        ..headers['Content-Type'] = 'application/json; charset=utf-8'
        ..body = jsonEncode(body);
    }

    final http.Response response;
    try {
      response = await http.Response.fromStream(await _http.send(request).timeout(_timeout));
    } on TimeoutException {
      throw const ApiException(message: 'Le serveur met trop de temps à répondre.');
    } on SocketException {
      throw const ApiException(message: 'Impossible de joindre le serveur. Vérifie ta connexion.');
    } on http.ClientException {
      throw const ApiException(message: 'Impossible de joindre le serveur. Vérifie ta connexion.');
    }

    final decoded = _decode(response);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded is Map<String, Object?> ? decoded['data'] : null;
    }
    throw _error(response.statusCode, decoded);
  }

  static Object? _decode(http.Response response) {
    if (response.bodyBytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return null;
    }
  }

  static ApiException _error(int status, Object? body) {
    final map = body is Map<String, Object?> ? body : const <String, Object?>{};
    final serverMessage = map['message'] is String ? map['message']! as String : null;
    final fieldErrors = <String, String>{
      if (map['details'] case final List<Object?> details)
        for (final d in details.whereType<Map<String, Object?>>())
          if ((d['loc'], d['msg']) case (final List<Object?> loc, final String msg)
              when loc.isNotEmpty)
            '${loc.last}': msg,
    };
    final message = switch (status) {
      _ when _readableStatuses.contains(status) && serverMessage != null => serverMessage,
      403 => 'Accès refusé par le serveur (clé d’application invalide).',
      422 => 'Certaines informations sont invalides.',
      _ => 'Le serveur a rencontré une erreur. Réessaie dans un instant.',
    };
    return ApiException(
      statusCode: status,
      code: map['error_code'] is String ? map['error_code']! as String : null,
      message: message,
      fieldErrors: fieldErrors,
    );
  }
}

final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(config: ref.watch(apiConfigProvider)),
);
