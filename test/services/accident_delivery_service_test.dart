import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/models/accident_delivery_status.dart';
import 'package:accident_alert_app/models/alert_channel.dart';
import 'package:accident_alert_app/models/api_exception.dart';
import 'package:accident_alert_app/services/accident_delivery_service.dart';
import 'package:accident_alert_app/services/api_client.dart';
import 'package:accident_alert_app/storage/session_store.dart';

import '../helpers/accident_test_data.dart';
import '../helpers/auth_test_data.dart';

/// Puts the service behind a fake HTTP layer and records what it asked for.
class Harness {
  Harness({required this.service, required this.requests});

  final AccidentDeliveryService service;
  final List<http.Request> requests;
}

/// Builds the service over a [MockClient] that answers with [respond].
Future<Harness> buildHarness(
  Future<http.Response> Function(http.Request request) respond,
) async {
  final SessionStore sessionStore = SessionStore();
  await sessionStore.save(sampleSession());

  final List<http.Request> requests = <http.Request>[];
  final AccidentDeliveryService service = AccidentDeliveryService(
    apiClient: ApiClient(
      sessionStore: sessionStore,
      baseUrl: 'http://10.0.2.2:8081',
      httpClient: MockClient((http.Request request) {
        requests.add(request);
        return respond(request);
      }),
    ),
  );

  return Harness(service: service, requests: requests);
}

void main() {
  setUp(() {
    // The session store writes through the secure-storage plugin, which has no
    // implementation in a unit test; the mock keeps the save local.
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('statusFor', () {
    test('reads the deliveries for the requested accident', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentDeliveryStatusBody(), 200),
      );

      final AccidentDeliveryStatus status = await harness.service.statusFor(42);

      expect(status.accidentId, 42);
      expect(status.deliveries, hasLength(3));
      expect(status.sentCount, 2);
      expect(status.failedCount, 1);
      expect(
        status.deliveries.map((d) => d.channel),
        contains(AlertChannel.ambulanceCall),
      );
    });

    test('asks the documented path, with the bearer token', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentDeliveryStatusBody(), 200),
      );

      await harness.service.statusFor(42);

      final http.Request request = harness.requests.single;
      expect(request.method, 'GET');
      expect(request.url.path, '/api/accident/42/deliveries');
      expect(request.headers['Authorization'], startsWith('Bearer '));
    });

    test('an empty list is a status, not a failure', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          accidentDeliveryStatusBody(
            deliveries: <Map<String, dynamic>>[],
            accidentStatus: 'CONFIRMING',
            alertSent: false,
          ),
          200,
        ),
      );

      final AccidentDeliveryStatus status = await harness.service.statusFor(42);

      expect(status.hasAttempts, isFalse);
      expect(status.accidentStatus, 'CONFIRMING');
    });

    test('a 404 is reported as notFound, not as a network failure', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(errorBody('Accident not found: 42'), 404),
      );

      await expectLater(
        harness.service.statusFor(42),
        throwsA(
          isA<ApiException>().having(
            (ApiException e) => e.kind,
            'kind',
            ApiFailureKind.notFound,
          ),
        ),
      );
    });

    test('a transport failure surfaces as a network error', () async {
      final Harness harness = await buildHarness(
        (_) async => throw http.ClientException('connection refused'),
      );

      await expectLater(
        harness.service.statusFor(42),
        throwsA(
          isA<ApiException>().having(
            (ApiException e) => e.kind,
            'kind',
            ApiFailureKind.network,
          ),
        ),
      );
    });

    test('a 2xx with no data cannot be read as "nothing attempted"', () async {
      // The backend sends an explicit empty list for that case, so a missing
      // payload is an envelope the app does not understand.
      final Harness harness = await buildHarness(
        (_) async =>
            http.Response('{"success":true,"message":"ok","data":null}', 200),
      );

      await expectLater(
        harness.service.statusFor(42),
        throwsA(
          isA<ApiException>().having(
            (ApiException e) => e.kind,
            'kind',
            ApiFailureKind.unknown,
          ),
        ),
      );
    });

    test('a payload with no accident id is refused', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          '{"success":true,"message":"ok","data":{"deliveries":[]}}',
          200,
        ),
      );

      await expectLater(
        harness.service.statusFor(42),
        throwsA(isA<ApiException>()),
      );
    });
  });
}
