import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/models/accident_alert_result.dart';
import 'package:accident_alert_app/models/accident_status.dart';
import 'package:accident_alert_app/services/accident_alert_service.dart';
import 'package:accident_alert_app/services/api_client.dart';
import 'package:accident_alert_app/services/api_endpoints.dart';
import 'package:accident_alert_app/storage/session_store.dart';

import '../helpers/accident_test_data.dart';
import '../helpers/auth_test_data.dart';

/// The service under test, plus the requests it was asked to make.
class Harness {
  Harness({required this.service, required this.requests});

  final AccidentAlertService service;
  final List<http.Request> requests;
}

/// Builds a service backed by a fake HTTP layer, signed in.
Future<Harness> buildHarness(
  Future<http.Response> Function(http.Request request) respond,
) async {
  final SessionStore sessionStore = SessionStore();
  await sessionStore.save(sampleSession());

  final List<http.Request> requests = <http.Request>[];

  final AccidentAlertService service = AccidentAlertService(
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
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('an accepted report', () {
    test('posts to the report endpoint with a bearer token', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );

      await harness.service.report(
        driverId: testDriverId,
        impact: sampleImpact(),
      );

      final http.Request request = harness.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, ApiEndpoints.accidentReport);
      expect(request.headers['Authorization'], startsWith('Bearer '));
    });

    test('returns the accident the backend stored', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          accidentReportBody(
            accident: accidentJson(id: 9, status: 'CONFIRMING'),
          ),
          201,
        ),
      );

      final AccidentAlertResult result = await harness.service.report(
        driverId: testDriverId,
        impact: sampleImpact(),
      );

      expect(result.outcome, AccidentAlertOutcome.accepted);
      expect(result.accident!.id, 9);
      expect(result.accident!.status, AccidentStatus.confirming);
      expect(result.wasAccepted, isTrue);
      expect(result.isUnknown, isFalse);
    });

    test(
      'a HIGH impact with the alert already sent is reported as such',
      () async {
        final Harness harness = await buildHarness(
          (_) async => http.Response(
            accidentReportBody(
              accident: accidentJson(status: 'ALERT_SENT', alertSent: true),
            ),
            201,
          ),
        );

        final AccidentAlertResult result = await harness.service.report(
          driverId: testDriverId,
          impact: sampleImpact(magnitudeG: 18),
        );

        expect(result.hasDispatchedAlert, isTrue);
        expect(result.summary, contains('emergency alert has been sent'));
      },
    );
  });

  group('a 5xx is an unknown outcome, never a failure', () {
    test('a 500 does not throw and is not accepted', () async {
      // ANALYSIS.md F1: the report endpoint answers 500 *after* it has
      // committed the accident and dispatched the alert. Treating that as a
      // failure is what leads to a duplicate ambulance call.
      final Harness harness = await buildHarness(
        (_) async => http.Response(errorBody('Internal server error'), 500),
      );

      final AccidentAlertResult result = await harness.service.report(
        driverId: testDriverId,
        impact: sampleImpact(),
      );

      expect(result.outcome, AccidentAlertOutcome.unknown);
      expect(result.isUnknown, isTrue);
      expect(result.wasAccepted, isFalse);
      expect(result.isKnownNotToHaveHappened, isFalse);
    });

    test('a 503 is equally unknown', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(errorBody('Service unavailable'), 503),
      );

      final AccidentAlertResult result = await harness.service.report(
        driverId: testDriverId,
        impact: sampleImpact(),
      );

      expect(result.isUnknown, isTrue);
    });
  });

  group('a timeout or transport failure is unknown', () {
    test('a timeout is unknown', () async {
      // A request that timed out may still have been processed by the server.
      // The client maps its own TimeoutException to a timeout failure, which
      // this service must read as unknown rather than as a failure.
      final Harness harness = await buildHarness(
        (_) async => throw TimeoutException('the server did not answer'),
      );

      final AccidentAlertResult result = await harness.service.report(
        driverId: testDriverId,
        impact: sampleImpact(),
      );

      expect(result.isUnknown, isTrue);
      expect(result.automaticRetryIsUnsafe, isTrue);
    });

    test(
      'an unreachable server is unknown, not a plain network error',
      () async {
        final Harness harness = await buildHarness(
          (_) async => throw http.ClientException('connection refused'),
        );

        final AccidentAlertResult result = await harness.service.report(
          driverId: testDriverId,
          impact: sampleImpact(),
        );

        expect(result.isUnknown, isTrue);
        expect(result.isKnownNotToHaveHappened, isFalse);
        expect(result.automaticRetryIsUnsafe, isTrue);
      },
    );
  });

  group('an unreadable 2xx is unknown', () {
    test('a 201 with no data cannot be confirmed', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          '{"success":true,"message":"recorded","data":null}',
          201,
        ),
      );

      final AccidentAlertResult result = await harness.service.report(
        driverId: testDriverId,
        impact: sampleImpact(),
      );

      expect(result.isUnknown, isTrue);
    });

    test('a 201 whose data is not a usable accident is unknown', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          '{"success":true,"message":"recorded","data":{"id":7}}',
          201,
        ),
      );

      final AccidentAlertResult result = await harness.service.report(
        driverId: testDriverId,
        impact: sampleImpact(),
      );

      expect(result.isUnknown, isTrue);
    });
  });

  group('a deliberate refusal recorded nothing', () {
    test('a 400 is rejected, not unknown', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          errorBody('Validation failed: {latitude=Latitude is required}'),
          400,
        ),
      );

      final AccidentAlertResult result = await harness.service.report(
        driverId: testDriverId,
        impact: sampleImpact(),
      );

      expect(result.outcome, AccidentAlertOutcome.rejected);
      expect(result.isKnownNotToHaveHappened, isTrue);
      expect(result.isUnknown, isFalse);
    });

    test('a rejected token is rejected, not unknown', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(errorBody('Unauthorized'), 403),
      );

      final AccidentAlertResult result = await harness.service.report(
        driverId: testDriverId,
        impact: sampleImpact(),
      );

      expect(result.outcome, AccidentAlertOutcome.rejected);
    });

    test('an unknown driver is rejected', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(errorBody('Driver not found: 7'), 404),
      );

      final AccidentAlertResult result = await harness.service.report(
        driverId: testDriverId,
        impact: sampleImpact(),
      );

      expect(result.outcome, AccidentAlertOutcome.rejected);
    });
  });

  group('an impact with no position', () {
    test('sends nothing and says why', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );

      final AccidentAlertResult result = await harness.service.report(
        driverId: testDriverId,
        impact: sampleImpact(withLocation: false),
      );

      expect(result.outcome, AccidentAlertOutcome.notSent);
      expect(result.isKnownNotToHaveHappened, isTrue);
      expect(result.summary, contains('no GPS position'));
      expect(
        harness.requests,
        isEmpty,
        reason: 'the backend requires coordinates, so nothing may be sent',
      );
    });
  });

  group('the request body', () {
    test('carries the driver id from the caller, not the user', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );

      await harness.service.report(
        driverId: testDriverId,
        impact: sampleImpact(),
      );

      expect(
        harness.requests.single.body,
        contains('"driverId":$testDriverId'),
      );
    });

    test('sends a single request', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );

      await harness.service.report(
        driverId: testDriverId,
        impact: sampleImpact(),
      );

      expect(
        harness.requests,
        hasLength(1),
        reason: 'one report; a retry is a second ambulance call',
      );
    });
  });
}
