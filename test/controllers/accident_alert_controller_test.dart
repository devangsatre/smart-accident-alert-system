import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/controllers/accident_alert_controller.dart';
import 'package:accident_alert_app/models/accident_alert_result.dart';
import 'package:accident_alert_app/sensors/impact_location_tracker.dart';
import 'package:accident_alert_app/sensors/location_source.dart';
import 'package:accident_alert_app/services/accident_alert_service.dart';
import 'package:accident_alert_app/services/accident_detection_service.dart';
import 'package:accident_alert_app/services/api_client.dart';
import 'package:accident_alert_app/services/confirmed_accident_trigger.dart';
import 'package:accident_alert_app/services/location_service.dart';
import 'package:accident_alert_app/storage/session_store.dart';

import '../helpers/accident_test_data.dart';
import '../helpers/auth_test_data.dart';
import '../helpers/fake_location_source.dart';
import '../helpers/fake_motion_source.dart';

/// The controller under test, its collaborators, and the recorded requests.
class Harness {
  Harness({
    required this.controller,
    required this.detection,
    required this.trigger,
    required this.motion,
    required this.requests,
  });

  final AccidentAlertController controller;
  final AccidentDetectionService detection;
  final ConfirmedAccidentTrigger trigger;
  final FakeMotionSource motion;
  final List<http.Request> requests;

  void dispose() {
    controller.dispose();
    trigger.dispose();
    detection.dispose();
  }
}

/// Builds a controller over a real service backed by a fake HTTP layer.
Future<Harness> buildHarness(
  Future<http.Response> Function(http.Request request) respond, {
  bool withLocation = true,
}) async {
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

  final FakeMotionSource motion = FakeMotionSource();
  final FakeLocationSource location = FakeLocationSource();
  if (!withLocation) {
    location.fixError = const LocationUnavailableException('no fix');
  }
  final LocationService locationService = LocationService(source: location);

  final AccidentDetectionService detection = AccidentDetectionService(
    motionSource: motion,
    locationService: locationService,
    locationTracker: ImpactLocationTracker(
      locationService: locationService,
      pollInterval: const Duration(hours: 1),
      postImpactWindow: Duration.zero,
    ),
  );

  final ConfirmedAccidentTrigger trigger = ConfirmedAccidentTrigger(
    detection: detection,
  );

  final AccidentAlertController controller = AccidentAlertController(
    service: service,
    trigger: trigger,
    driverId: testDriverId,
  );

  return Harness(
    controller: controller,
    detection: detection,
    trigger: trigger,
    motion: motion,
    requests: requests,
  );
}

/// Starts the detector, takes a fix, and feeds one impact.
Future<void> detectAccident(Harness harness) async {
  await harness.detection.start();
  await harness.detection.refreshLocation();
  harness.detection.submitAccelerometerSample(
    sampleImpactAt(DateTime.now(), magnitudeG: 9),
  );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  tearDown(() {});

  group('reportPendingAccident', () {
    test('sends the pending accident once', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      await detectAccident(harness);

      final AccidentAlertResult? result = await harness.controller
          .reportPendingAccident();

      expect(result, isNotNull);
      expect(result!.wasAccepted, isTrue);
      expect(harness.requests, hasLength(1));

      harness.dispose();
      await harness.motion.close();
    });

    test('does nothing when there is no pending accident', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      await harness.detection.start();

      final AccidentAlertResult? result = await harness.controller
          .reportPendingAccident();

      expect(result, isNull);
      expect(harness.requests, isEmpty);

      harness.dispose();
      await harness.motion.close();
    });

    test('a second call for the same impact sends nothing', () async {
      // The guarantee the whole phase exists for: one crash, one report.
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      await detectAccident(harness);

      await harness.controller.reportPendingAccident();
      final AccidentAlertResult? second = await harness.controller
          .reportPendingAccident();

      expect(second, isNull);
      expect(
        harness.requests,
        hasLength(1),
        reason: 'a second report could place a second ambulance call',
      );

      harness.dispose();
      await harness.motion.close();
    });

    test('canReport is false once the accident has been sent', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      await detectAccident(harness);

      expect(harness.controller.canReport, isTrue);
      await harness.controller.reportPendingAccident();
      expect(harness.controller.canReport, isFalse);
      expect(
        harness.controller.blockingReason,
        contains('already been reported'),
      );

      harness.dispose();
      await harness.motion.close();
    });

    test('an accident with no GPS is not sent but is acknowledged', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
        withLocation: false,
      );
      await harness.detection.start();
      harness.detection.submitAccelerometerSample(
        sampleImpactAt(DateTime.now(), magnitudeG: 9),
      );

      final AccidentAlertResult? result = await harness.controller
          .reportPendingAccident();

      expect(result, isNull);
      expect(harness.requests, isEmpty);
      expect(harness.trigger.hasPendingAccident, isFalse);

      harness.dispose();
      await harness.motion.close();
    });
  });

  group('an unknown outcome is not retried', () {
    test('a 500 leaves the accident acknowledged and unretryable', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(errorBody('Internal server error'), 500),
      );
      await detectAccident(harness);

      final AccidentAlertResult? result = await harness.controller
          .reportPendingAccident();

      expect(result!.isUnknown, isTrue);
      expect(harness.controller.lastResult!.isUnknown, isTrue);

      // The accident must not be offered again, and a second call must not
      // reach the network - that is the forbidden automatic retry.
      expect(harness.controller.canReport, isFalse);
      final AccidentAlertResult? second = await harness.controller
          .reportPendingAccident();
      expect(second, isNull);
      expect(harness.requests, hasLength(1));

      harness.dispose();
      await harness.motion.close();
    });

    test('a transport failure is likewise not retried', () async {
      final Harness harness = await buildHarness(
        (_) async => throw http.ClientException('connection refused'),
      );
      await detectAccident(harness);

      await harness.controller.reportPendingAccident();
      await harness.controller.reportPendingAccident();

      expect(harness.requests, hasLength(1));
      expect(harness.controller.lastResult!.isUnknown, isTrue);

      harness.dispose();
      await harness.motion.close();
    });
  });

  group('outcome state', () {
    test('exposes the accepted accident for the screen', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          accidentReportBody(accident: accidentJson(id: 99)),
          201,
        ),
      );
      await detectAccident(harness);

      await harness.controller.reportPendingAccident();

      expect(harness.controller.lastAcceptedAccident!.id, 99);

      harness.dispose();
      await harness.motion.close();
    });

    test('clearLastResult forgets the outcome', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      await detectAccident(harness);
      await harness.controller.reportPendingAccident();

      harness.controller.clearLastResult();

      expect(harness.controller.lastResult, isNull);

      harness.dispose();
      await harness.motion.close();
    });

    test('notifies listeners when the outcome arrives', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      await detectAccident(harness);

      int notifications = 0;
      void listener() => notifications++;
      harness.controller.addListener(listener);
      addTearDown(() => harness.controller.removeListener(listener));

      await harness.controller.reportPendingAccident();

      expect(notifications, greaterThan(0));

      harness.dispose();
      await harness.motion.close();
    });
  });
}
