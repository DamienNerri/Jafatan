import 'dart:convert';

import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/api/api_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late http.Request last;

  ApiClient client(int status, Object? body) => ApiClient(
    config: const ApiConfig(baseUrl: 'http://api.test', apiKey: 'k'),
    httpClient: MockClient((request) async {
      last = request;
      return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    }),
  );

  test('envoie la clé, ignore les paramètres nuls et renvoie `data`', () async {
    final data = await client(200, {
      'success': true,
      'message': 'ok',
      'data': {'name': 'Œufs'},
    }).get('/x', query: {'a': '1', 'b': null});

    expect(data, {'name': 'Œufs'});
    expect(last.headers['X-API-Key'], 'k');
    expect(last.url.toString(), 'http://api.test/x?a=1');
  });

  test('POST encode le corps en JSON', () async {
    await client(201, {'success': true, 'data': null}).post('/x', {'weight_kg': 82.5});
    expect(jsonDecode(last.body), {'weight_kg': 82.5});
    expect(last.headers['Content-Type'], startsWith('application/json'));
  });

  test('409 : le message français du serveur est affichable', () async {
    final call = client(409, {
      'success': false,
      'error_code': 'HTTP_409',
      'message': 'Ce programme est terminé.',
    }).post('/x');
    await expectLater(
      call,
      throwsA(
        isA<ApiException>()
            .having((e) => e.message, 'message', 'Ce programme est terminé.')
            .having((e) => e.isConflict, 'isConflict', isTrue),
      ),
    );
  });

  test('422 : erreurs par champ (dernier élément de loc)', () async {
    final call = client(422, {
      'success': false,
      'error_code': 'VALIDATION_ERROR',
      'message': 'The submitted data is invalid.',
      'details': [
        {
          'loc': ['body', 'height_cm'],
          'msg': 'Input should be greater than 50',
        },
      ],
    }).post('/x');
    await expectLater(
      call,
      throwsA(
        isA<ApiException>()
            .having((e) => e.message, 'message', 'Certaines informations sont invalides.')
            .having((e) => e.fieldErrors, 'fieldErrors', {
              'height_cm': 'Input should be greater than 50',
            }),
      ),
    );
  });

  test('500 : message générique, jamais le texte technique du serveur', () async {
    final call = client(500, {'message': 'An internal server error occurred.'}).get('/x');
    await expectLater(
      call,
      throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('Réessaie'))),
    );
  });

  test('serveur injoignable : message de connexion', () async {
    final api = ApiClient(
      config: const ApiConfig(baseUrl: 'http://api.test', apiKey: 'k'),
      httpClient: MockClient((_) => throw http.ClientException('refused')),
    );
    await expectLater(
      api.get('/x'),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', isNull)),
    );
  });
}
