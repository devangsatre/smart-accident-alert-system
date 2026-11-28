import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/models/accident_severity.dart';
import 'package:accident_alert_app/screens/accident_monitor_screen.dart';
import 'package:accident_alert_app/sensors/impact_location_tracker.dart';
import 'package:accident_alert_app/sensors/location_source.dart';
import 'package:accident_alert_app/sensors/motion_source.dart';
import 'package:accident_alert_app/services/accident_detection_service.dart';
import 'package:accident_alert_app/services/location_service.dart';

import '../helpers/accident_test_data.dart';
import '../helpers/auth_test_data.dart';
import '../helpers/fake_location_source.dart';
import '../helpers/fake_motion_source.dart';

/// The screen's wiring: the fakes it is driven through, the objects it shows,
/// and the requests its report panel made.
class ScreenHarness {
  ScreenHarness({
    required this.services,
    required this.motion,
    required this.location,
    required this.requests,
  });

  final AppServices services;
  final FakeMotionSource motion;
  final FakeLocationSource location;

  /// Every HTTP request the screen's report panel sent.
  ///
  /// Empty unless a test actually pressed the send button - nothing else on this
  /// screen may reach the network, which is itself worth asserting.
  final List<http.Request> requests;

  /// The service under test, which the screen reads and drives.
  AccidentDetectionService get detection => services.accidentDetectionService;

  /// Stops monitoring and releases the fakes.
  ///
  /// Called from inside the test body rather than from `addTearDown`, and that
  /// ordering is the whole point. Monitoring runs a periodic GPS poll, and the
  /// framework's "a Timer is still pending even after the widget tree was
  /// disposed" assertion runs *before* tear-down callbacks do - so a tear-down
  /// that stopped the tracker would still leave the timer pending at the moment
  /// the check happens, and every test that switched monitoring on would fail
  /// on the leak rather than on its own subject.
  Future<void> dispose(WidgetTester tester) async {
    await detection.stop();
    // Unmount the screen first, so nothing is listening when the notifier it
    // was built against is disposed. Unmounting also disposes the screen's own
    // `AccidentAlertController`, which is what stops it from being notified by
    // the long-lived trigger afterwards.
    await tester.pumpWidget(const SizedBox.shrink());
    detection.dispose();
    await motion.close();
  }
}

/// Builds the screen over fakes, with a detection service that never waits.
///
/// The service is injected rather than left to `AppServices` so its location
/// tracker can be given a long poll interval: at the production value the poll
/// would fire mid-test and make the assertions depend on wall time.
///
/// [respond] backs the report endpoint. It defaults to a successful report so a
/// test that never intends to send still cannot reach the real network, and so
/// a test that does sends against a fixture rather than a live server.
Future<ScreenHarness> pumpMonitor(
  WidgetTester tester, {
  Future<http.Response> Function(http.Request request)? respond,
}) async {
  final FakeMotionSource motion = FakeMotionSource();
  final FakeLocationSource location = FakeLocationSource();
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

  final List<http.Request> requests = <http.Request>[];
  final MockClient httpClient = MockClient((http.Request request) {
    requests.add(request);
    final Future<http.Response> Function(http.Request) handler =
        respond ?? (_) async => http.Response(accidentReportBody(), 201);
    return handler(request);
  });

  final AppServices services = AppServices(
    motionSource: motion,
    locationSource: location,
    accidentDetectionService: detection,
    httpClient: httpClient,
  );

  // A signed-in session, so the report panel's bearer token is present and a
  // send is a genuine end-to-end exercise rather than a guaranteed refusal.
  await services.sessionStore.save(sampleSession());

  await tester.pumpWidget(
    MaterialApp(
      home: AccidentMonitorScreen(services: services, driverId: testDriverId),
    ),
  );

  return ScreenHarness(
    services: services,
    motion: motion,
    location: location,
    requests: requests,
  );
}

/// Runs one test against a freshly mounted monitoring screen.
///
/// Wraps `testWidgets` so every test gets the same mount and the same in-body
/// teardown, which is what keeps the poll timer from being reported as leaked.
///
/// [respond] is threaded through to [pumpMonitor] so a test that needs more than
/// the default report answer - the delivery-status panel, for instance, which
/// reads a second endpoint - can route each request itself.
void monitorTest(
  String description,
  Future<void> Function(WidgetTester tester, ScreenHarness harness) body, {
  Future<http.Response> Function(http.Request request)? respond,
}) {
  testWidgets(description, (WidgetTester tester) async {
    final ScreenHarness harness = await pumpMonitor(tester, respond: respond);

    await body(tester, harness);

    await harness.dispose(tester);
  });
}

/// Toggles the monitoring switch, scrolling it into view first.
Future<void> toggleMonitoring(WidgetTester tester) async {
  final Finder switcher = find.byType(SwitchListTile);
  await tester.ensureVisible(switcher);
  await tester.pump();
  await tester.tap(switcher);
  await tester.pump();
}

/// Taps a simulation button, scrolling it into view first.
Future<void> tapButton(WidgetTester tester, String label) async {
  final Finder button = find.text(label);
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  await tester.pump();
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  monitorTest('starts stopped, saying nothing is being watched', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    expect(harness.detection.isMonitoring, isFalse);
    expect(find.text('Accident monitoring'), findsOneWidget);
    expect(find.text('Stopped'), findsOneWidget);
    expect(find.text('0 impacts'), findsOneWidget);
  });

  monitorTest('shows both sensors with nothing read yet', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    expect(find.text('Accelerometer'), findsOneWidget);
    expect(find.text('Gyroscope'), findsOneWidget);
    expect(find.textContaining('No reading yet'), findsOneWidget);
  });

  monitorTest('does not subscribe to the sensors before monitoring starts', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    expect(harness.motion.accelerometerStreamRequests, 0);
    expect(harness.motion.gyroscopeStreamRequests, 0);
  });

  monitorTest('turning monitoring on starts the sensors', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    await toggleMonitoring(tester);

    expect(find.text('Watching'), findsOneWidget);
    expect(harness.motion.accelerometerStreamRequests, 1);
    expect(harness.motion.gyroscopeStreamRequests, 1);
  });

  monitorTest('turning it off again stops the sensors', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    await toggleMonitoring(tester);
    await toggleMonitoring(tester);

    expect(find.text('Stopped'), findsOneWidget);
    expect(harness.detection.isMonitoring, isFalse);
  });

  monitorTest('the test buttons are disabled until monitoring is on', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    final Finder label = find.text('Simulate medium impact');
    await tester.ensureVisible(label);
    await tester.pump();

    final OutlinedButton button = tester.widget<OutlinedButton>(
      find.ancestor(of: label, matching: find.byType(OutlinedButton)),
    );

    expect(button.onPressed, isNull);
  });

  monitorTest('a simulated impact is shown end to end', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    await toggleMonitoring(tester);
    await tapButton(tester, 'Simulate medium impact');

    // The severity badge appears twice by design: once on the impact record,
    // once on the report panel that offers the same accident to be sent.
    expect(find.text('Medium severity'), findsWidgets);
    expect(find.text('1 impact'), findsOneWidget);
  });

  monitorTest('a high-severity impact is shown as HIGH', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    await toggleMonitoring(tester);
    await tapButton(tester, 'Simulate high impact');

    // Twice, as above: the record and the report offer both name the band.
    expect(find.text('High severity'), findsWidgets);
  });

  monitorTest('a simulated dropped phone is flagged as suspicious', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    await toggleMonitoring(tester);
    await tapButton(tester, 'Simulate a dropped phone');

    expect(find.text('Low severity'), findsWidgets);
    expect(find.text('Looks like it may not be a crash'), findsOneWidget);
    expect(find.textContaining('free-fall detected'), findsOneWidget);
  });

  monitorTest('the record can be cleared without losing the tally', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    await toggleMonitoring(tester);
    await tapButton(tester, 'Simulate low impact');

    expect(find.text('Low severity'), findsWidgets);

    await tapButton(tester, 'Clear this record');

    expect(find.text('Low severity'), findsNothing);
    expect(find.text('1 impact'), findsOneWidget);
  });

  monitorTest('says plainly that nothing is sent for a record', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    // The note lives on the impact record itself, so there has to be a record
    // for it to be read - and that is the point: it says *this* record has not
    // been sent, which is only meaningful once there is one.
    await toggleMonitoring(tester);
    await tapButton(tester, 'Simulate medium impact');

    expect(find.textContaining('Nothing has been sent'), findsOneWidget);
  });

  monitorTest('explains that a missing GPS leaves the speed checks unrun', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    harness.location.fixError = const LocationUnavailableException('no fix');
    await toggleMonitoring(tester);

    expect(find.textContaining('No GPS speed yet'), findsOneWidget);
    expect(find.text('No GPS fix yet.'), findsOneWidget);
  });

  monitorTest('shows a coordinate fix and speed once one is available', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    harness.location.fix = sampleLocationSample(speedKmh: 47);
    await harness.detection.refreshLocation();
    await tester.pump();

    expect(find.text('19.876200, 75.343300'), findsOneWidget);
    expect(find.textContaining('47.0 km/h'), findsOneWidget);
  });

  monitorTest('says so when the accelerometer cannot be read', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    harness.motion.accelerometerUnavailable = const MotionUnavailableException(
      'This device has no accelerometer.',
    );

    await toggleMonitoring(tester);

    expect(find.text('Cannot detect'), findsOneWidget);
    expect(find.text('This device has no accelerometer.'), findsOneWidget);
  });

  monitorTest('reports the severity the detector actually produced', (
    WidgetTester tester,
    ScreenHarness harness,
  ) async {
    await toggleMonitoring(tester);
    await tapButton(tester, 'Simulate low impact');

    expect(harness.detection.latestImpact!.severity, AccidentSeverity.low);
  });

  group('the report panel', () {
    monitorTest('says there is nothing to report before an impact', (
      WidgetTester tester,
      ScreenHarness harness,
    ) async {
      expect(
        find.textContaining('No accident is waiting to be reported'),
        findsOneWidget,
      );
      expect(find.text('Send this accident to the server'), findsNothing);
    });

    monitorTest('offers a detected accident for reporting', (
      WidgetTester tester,
      ScreenHarness harness,
    ) async {
      await toggleMonitoring(tester);
      await tapButton(tester, 'Simulate medium impact');

      final Finder send = find.text('Send this accident to the server');
      await tester.ensureVisible(send);
      await tester.pump();

      expect(send, findsOneWidget);
    });

    monitorTest('sends exactly once and reports the accepted outcome', (
      WidgetTester tester,
      ScreenHarness harness,
    ) async {
      await toggleMonitoring(tester);
      await tapButton(tester, 'Simulate medium impact');

      final Finder send = find.text('Send this accident to the server');
      await tester.ensureVisible(send);
      await tester.pump();
      await tester.tap(send);

      // Let the request resolve and the panel rebuild with its outcome. The
      // send is a real async round trip through the mock HTTP client, so the
      // first pump paints the in-flight spinner and later ones paint the result.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(
        harness.requests,
        hasLength(1),
        reason: 'one crash, one report - a second is a second ambulance call',
      );
      expect(harness.requests.single.url.path, contains('/api/accident'));

      // The outcome replaces the offer, so the accident cannot be sent twice.
      expect(find.text('Reported'), findsOneWidget);
      expect(find.text('Send this accident to the server'), findsNothing);
    });

    monitorTest('nothing is sent until the driver presses send', (
      WidgetTester tester,
      ScreenHarness harness,
    ) async {
      await toggleMonitoring(tester);
      await tapButton(tester, 'Simulate high impact');
      await tester.pump();

      expect(
        harness.requests,
        isEmpty,
        reason: 'detection records; only the send button reports',
      );
    });
  });

  group('the delivery panel', () {
    monitorTest('says a report has to happen before anything is read', (
      WidgetTester tester,
      ScreenHarness harness,
    ) async {
      final Finder panel = find.text('What was delivered');
      await tester.ensureVisible(panel);
      await tester.pump();

      expect(panel, findsOneWidget);
      expect(find.textContaining('Report an accident first'), findsOneWidget);
      expect(find.text('Read the record'), findsNothing);
    });

    monitorTest(
      'reads the delivery record for the accident it reported',
      (WidgetTester tester, ScreenHarness harness) async {
        await toggleMonitoring(tester);
        await tapButton(tester, 'Simulate medium impact');

        final Finder send = find.text('Send this accident to the server');
        await tester.ensureVisible(send);
        await tester.pump();
        await tester.tap(send);
        await tester.pumpAndSettle();

        final Finder read = find.text('Read the record');
        await tester.ensureVisible(read);
        await tester.pump();
        await tester.tap(read);
        await tester.pumpAndSettle();

        // One report, then one read of that reported accident's deliveries.
        expect(harness.requests, hasLength(2));
        expect(
          harness.requests.last.url.path,
          '/api/accident/42/deliveries',
          reason: 'the panel asks about the accident the report created',
        );

        // The panel joins its non-zero counts onto one line.
        expect(find.textContaining('2 sent'), findsOneWidget);
        expect(find.text('Ambulance call'), findsOneWidget);
      },
      respond: (http.Request request) async {
        if (request.url.path.endsWith('/deliveries')) {
          return http.Response(accidentDeliveryStatusBody(), 200);
        }
        return http.Response(accidentReportBody(), 201);
      },
    );
  });
}
