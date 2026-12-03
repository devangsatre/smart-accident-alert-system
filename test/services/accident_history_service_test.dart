import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/models/accident_history_entry.dart';
import 'package:accident_alert_app/models/api_exception.dart';
import 'package:accident_alert_app/services/accident_history_service.dart';
import 'package:accident_alert_app/services/api_client.dart';
import 'package:accident_alert_app/storage/session_store.dart';

import '../helpers/accident_test_data.dart';
import '../helpers/auth_test_data.dart';

/// The service plus the requests it made, so a test can assert what went over
/// the wire rather than only what came back.
class HistoryHarness {
  HistoryHarness({required this.service, required this.requests});

  final AccidentHistoryService service;
  final List<http.Request> requests;
}

/// Builds the service over a [MockClient] answering with [respond].
///
/// [signedIn] false leaves the session store empty, which is how the
/// "no token, no request" rule is exercised.
Future<HistoryHarness> buildHarness(
  Future<http.Response> Function(http.Request request) respond, {
  bool signedIn = true,
}) async {
  final SessionStore sessionStore = SessionStore();

  if (signedIn) {
    await sessionStore.save(sampleSession());
  }

  final List<http.Request> requests = <http.Request>[];
  final AccidentHistoryService service = AccidentHistoryService(
    apiClient: ApiClient(
      sessionStore: sessionStore,
      baseUrl: 'http://10.0.2.2:8081',
      httpClient: MockClient((http.Request request) {
        requests.add(request);
        return respond(request);
      }),
    ),
  );

  return HistoryHarness(service: service, requests: requests);
}

/// The ids of [entries], for order-sensitive assertions.
List<int> idsOf(List<AccidentHistoryEntry> entries) =>
    entries.map((AccidentHistoryEntry e) => e.id).toList();

void main() {
  setUp(() {
    // The session store writes through the secure-storage plugin, which has no
    // implementation in a unit test; the mock keeps the save local.
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('historyFor', () {
    test('reads every row the backend returned, in its own order', () async {
      final HistoryHarness harness = await buildHarness(
        (_) async => http.Response(
          accidentHistoryBody(
            accidents: <Map<String, dynamic>>[
              accidentHistoryRowJson(id: 43, detectedAt: '2026-09-20T08:00:00'),
              accidentHistoryRowJson(id: 42, detectedAt: '2026-09-19T17:00:00'),
            ],
          ),
          200,
        ),
      );

      final List<AccidentHistoryEntry> entries = await harness.service
          .historyFor(testDriverId);

      expect(idsOf(entries), <int>[43, 42]);
      expect(
        entries.first.detectedAt!.isAfter(entries.last.detectedAt!),
        isTrue,
        reason: 'the screen renders the backend order as-is',
      );
    });

    test(
      'asks the history path for the session driver, with the token',
      () async {
        final HistoryHarness harness = await buildHarness(
          (_) async => http.Response(accidentHistoryBody(), 200),
        );

        await harness.service.historyFor(testDriverId);

        final http.Request request = harness.requests.single;
        expect(request.method, 'GET');
        expect(request.url.path, '/api/accident/history');
        expect(request.url.queryParameters['driverId'], '$testDriverId');
        expect(
          request.headers['Authorization'],
          startsWith('Bearer '),
          reason: 'the endpoint is authenticated',
        );
      },
    );

    test('an empty history is an empty list, not a failure', () async {
      final HistoryHarness harness = await buildHarness(
        (_) async => http.Response(
          accidentHistoryBody(accidents: <Map<String, dynamic>>[]),
          200,
        ),
      );

      expect(await harness.service.historyFor(testDriverId), isEmpty);
    });

    test('a row without an id is dropped, the rest survive', () async {
      final Map<String, dynamic> broken = accidentHistoryRowJson(id: 99);
      broken.remove('id');

      final HistoryHarness harness = await buildHarness(
        (_) async => http.Response(
          accidentHistoryBody(
            accidents: <Map<String, dynamic>>[broken, accidentHistoryRowJson()],
          ),
          200,
        ),
      );

      final List<AccidentHistoryEntry> entries = await harness.service
          .historyFor(testDriverId);

      expect(entries, hasLength(1));
      expect(entries.single.id, 42);
    });

    test(
      'a non-object element is ignored rather than failing the list',
      () async {
        // `ApiResponse.listData` filters to maps. A backend that slipped a
        // number into the array must not take the whole history down with it.
        final String body = jsonEncode(<String, dynamic>{
          'success': true,
          'message': 'ok',
          'data': <Object>[42, accidentHistoryRowJson()],
          'timestamp': '2026-09-19T17:05:00',
        });

        final HistoryHarness harness = await buildHarness(
          (_) async => http.Response(body, 200),
        );

        final List<AccidentHistoryEntry> entries = await harness.service
            .historyFor(testDriverId);

        expect(entries.single.id, 42);
      },
    );

    test('a 2xx with null data is refused, not read as no accidents', () async {
      // The backend writes an explicit empty array for a driver who has never
      // crashed, so a null payload is an envelope the app does not understand.
      final HistoryHarness harness = await buildHarness(
        (_) async =>
            http.Response('{"success":true,"message":"ok","data":null}', 200),
      );

      await expectLater(
        harness.service.historyFor(testDriverId),
        throwsA(
          isA<ApiException>().having(
            (ApiException e) => e.kind,
            'kind',
            ApiFailureKind.server,
          ),
        ),
      );
    });

    test('a 2xx whose data is an object is refused', () async {
      final HistoryHarness harness = await buildHarness(
        (_) async => http.Response(
          '{"success":true,"message":"ok","data":{"id":42}}',
          200,
        ),
      );

      await expectLater(
        harness.service.historyFor(testDriverId),
        throwsA(isA<ApiException>()),
      );
    });

    test('a 403 for another driver is unauthorized, so the UI offers sign-in '
        'rather than an empty history', () async {
      // `OwnershipGuard.resolveDriver` answers 403 when the query parameter
      // names somebody else. Reading that as "no accidents" would hide the
      // security rule from the driver and from the next developer.
      final HistoryHarness harness = await buildHarness(
        (_) async => http.Response(
          errorBody('You can only act on your own driver account.'),
          403,
        ),
      );

      await expectLater(
        harness.service.historyFor(testDriverId),
        throwsA(
          isA<ApiException>()
              .having(
                (ApiException e) => e.kind,
                'kind',
                ApiFailureKind.unauthorized,
              )
              .having(
                (ApiException e) => e.requiresSignIn,
                'requiresSignIn',
                isTrue,
              )
              .having(
                (ApiException e) => e.message,
                'message',
                'You can only act on your own driver account.',
              ),
        ),
      );
    });

    test('a 401 for an expired token is unauthorized', () async {
      final HistoryHarness harness = await buildHarness(
        (_) async => http.Response(errorBody('Unauthorized'), 401),
      );

      await expectLater(
        harness.service.historyFor(testDriverId),
        throwsA(
          isA<ApiException>().having(
            (ApiException e) => e.kind,
            'kind',
            ApiFailureKind.unauthorized,
          ),
        ),
      );
    });

    test('a server failure is retryable, not a sign-in problem', () async {
      final HistoryHarness harness = await buildHarness(
        (_) async =>
            http.Response(errorBody('Internal server error: boom'), 500),
      );

      await expectLater(
        harness.service.historyFor(testDriverId),
        throwsA(
          isA<ApiException>()
              .having((ApiException e) => e.kind, 'kind', ApiFailureKind.server)
              .having((ApiException e) => e.isRetryable, 'isRetryable', isTrue)
              .having(
                (ApiException e) => e.requiresSignIn,
                'requiresSignIn',
                isFalse,
              ),
        ),
      );
    });

    test('a transport failure is a network error', () async {
      final HistoryHarness harness = await buildHarness(
        (_) async => throw http.ClientException('connection refused'),
      );

      await expectLater(
        harness.service.historyFor(testDriverId),
        throwsA(
          isA<ApiException>().having(
            (ApiException e) => e.kind,
            'kind',
            ApiFailureKind.network,
          ),
        ),
      );
    });

    test(
      'with no stored session it refuses before reaching the network',
      () async {
        final HistoryHarness harness = await buildHarness(
          (_) async => http.Response(accidentHistoryBody(), 200),
          signedIn: false,
        );

        await expectLater(
          harness.service.historyFor(testDriverId),
          throwsA(
            isA<ApiException>().having(
              (ApiException e) => e.kind,
              'kind',
              ApiFailureKind.unauthorized,
            ),
          ),
        );

        expect(
          harness.requests,
          isEmpty,
          reason:
              'an unauthenticated request cannot succeed, so it is not sent',
        );
      },
    );
  });
}
