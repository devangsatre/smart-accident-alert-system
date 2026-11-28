import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/models/api_exception.dart';
import 'package:accident_alert_app/models/api_response.dart';
import 'package:accident_alert_app/services/api_client.dart';
import 'package:accident_alert_app/storage/session_store.dart';

import '../helpers/auth_test_data.dart';

/// A client wired to a fake HTTP layer, plus the requests it was asked to make.
class RecordedClient {
  RecordedClient({required this.client, required this.requests});

  final ApiClient client;
  final List<http.Request> requests;

  http.Request get lastRequest => requests.last;
}

/// Builds the harness.
///
/// Async because storing the session really writes to storage - awaiting it
/// matters, since the client reads the token on the very first request.
Future<RecordedClient> buildClient({
  required Future<http.Response> Function(http.Request request) respond,
  bool signedIn = true,
  String baseUrl = 'http://10.0.2.2:8081',
}) async {
  final SessionStore store = SessionStore();
  if (signedIn) {
    await store.save(sampleSession());
  }

  final List<http.Request> requests = <http.Request>[];

  final ApiClient client = ApiClient(
    sessionStore: store,
    baseUrl: baseUrl,
    httpClient: MockClient((http.Request request) {
      requests.add(request);
      return respond(request);
    }),
  );

  return RecordedClient(client: client, requests: requests);
}

Future<http.Response> ok(http.Request request) async {
  return http.Response(loginSuccessBody(), 200);
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('request shape', () {
    test('builds the URL from the configured base URL', () async {
      final RecordedClient harness = await buildClient(respond: ok);

      await harness.client.post('/api/auth/login', authenticated: false);

      expect(
        harness.lastRequest.url.toString(),
        'http://10.0.2.2:8081/api/auth/login',
      );
    });

    test('a trailing slash on the base URL does not double up', () async {
      final RecordedClient harness = await buildClient(
        baseUrl: 'http://10.0.2.2:8081/',
        respond: ok,
      );

      await harness.client.post('/api/auth/login', authenticated: false);

      expect(
        harness.lastRequest.url.toString(),
        'http://10.0.2.2:8081/api/auth/login',
      );
    });

    test('sends JSON and accepts JSON', () async {
      final RecordedClient harness = await buildClient(respond: ok);

      await harness.client.post(
        '/api/auth/login',
        body: <String, dynamic>{'email': testEmail, 'password': 'secret123'},
        authenticated: false,
      );

      final http.Request request = harness.lastRequest;
      expect(request.headers['Content-Type'], contains('application/json'));
      expect(request.headers['Accept'], contains('application/json'));
      expect(jsonDecode(request.body), <String, dynamic>{
        'email': testEmail,
        'password': 'secret123',
      });
    });
  });

  group('bearer token', () {
    test('authenticated requests carry the stored token', () async {
      final RecordedClient harness = await buildClient(respond: ok);
      final String token = harness.client.sessionStore.current!.token;

      await harness.client.get('/api/accident/all');

      expect(harness.lastRequest.headers['Authorization'], 'Bearer $token');
    });

    test('public requests carry no Authorization header', () async {
      final RecordedClient harness = await buildClient(respond: ok);

      await harness.client.post('/api/auth/login', authenticated: false);

      expect(
        harness.lastRequest.headers.containsKey('Authorization'),
        isFalse,
      );
    });

    test('an authenticated request with no session fails without calling out',
        () async {
      final RecordedClient harness = await buildClient(
        signedIn: false,
        respond: ok,
      );

      await expectLater(
        harness.client.get('/api/accident/all'),
        throwsA(
          isA<ApiException>().having(
            (ApiException error) => error.kind,
            'kind',
            ApiFailureKind.unauthorized,
          ),
        ),
      );

      expect(
        harness.requests,
        isEmpty,
        reason: 'no point asking the backend a question it must refuse',
      );
    });

    test('a token saved later is picked up on the next request', () async {
      // The client reads the session per request rather than capturing it, so
      // signing in mid-session works without rebuilding the client.
      final RecordedClient harness = await buildClient(
        signedIn: false,
        respond: ok,
      );

      await harness.client.sessionStore.save(sampleSession());
      await harness.client.get('/api/accident/all');

      expect(
        harness.lastRequest.headers['Authorization'],
        startsWith('Bearer '),
      );
    });
  });

  group('responses', () {
    test('a success envelope is parsed', () async {
      final RecordedClient harness = await buildClient(respond: ok);

      final ApiResponse response = await harness.client.post(
        '/api/auth/login',
        authenticated: false,
      );

      expect(response.success, isTrue);
      expect(response.message, 'Login successful');
      expect(response.objectData?['driverId'], testDriverId);
    });

    test('non-ASCII text survives the round trip', () async {
      // `response.body` falls back to latin-1 without a charset, which would
      // mangle this - the client decodes the raw bytes as UTF-8 instead.
      const String name = 'Rahul "राहुल" Sharma';
      final RecordedClient harness = await buildClient(
        respond: (_) async =>
            http.Response.bytes(utf8.encode(loginSuccessBody(name: name)), 200),
      );

      final ApiResponse response = await harness.client.post(
        '/api/auth/login',
        authenticated: false,
      );

      expect(response.objectData?['name'], name);
    });

    test('an error status becomes an ApiException', () async {
      final RecordedClient harness = await buildClient(
        respond: (_) async =>
            http.Response(errorBody('Invalid email or password'), 401),
      );

      await expectLater(
        harness.client.post('/api/auth/login', authenticated: false),
        throwsA(
          isA<ApiException>()
              .having(
                (ApiException error) => error.kind,
                'kind',
                ApiFailureKind.unauthorized,
              )
              .having(
                (ApiException error) => error.message,
                'message',
                'Invalid email or password',
              ),
        ),
      );
    });

    test('a 2xx body without the envelope is reported, not parsed', () async {
      final RecordedClient harness = await buildClient(
        respond: (_) async => http.Response('{"unexpected":true}', 200),
      );

      // The envelope is absent, so `success` reads false - and the auth
      // service is what turns that into a user-facing failure.
      final ApiResponse response = await harness.client.post(
        '/api/auth/login',
        authenticated: false,
      );

      expect(response.success, isFalse);
      expect(response.objectData, isNull);
    });

    test('a 2xx body that is not JSON at all is reported', () async {
      final RecordedClient harness = await buildClient(
        respond: (_) async => http.Response('<html>hi</html>', 200),
      );

      await expectLater(
        harness.client.post('/api/auth/login', authenticated: false),
        throwsA(isA<ApiException>()),
      );
    });

    test('a transport failure becomes a network error', () async {
      final RecordedClient harness = await buildClient(
        respond: (_) async => throw http.ClientException('connection refused'),
      );

      await expectLater(
        harness.client.post('/api/auth/login', authenticated: false),
        throwsA(
          isA<ApiException>().having(
            (ApiException error) => error.kind,
            'kind',
            ApiFailureKind.network,
          ),
        ),
      );
    });
  });
}
