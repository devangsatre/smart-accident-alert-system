import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/controllers/accident_confirmation_controller.dart';
import 'package:accident_alert_app/models/accident_severity.dart';
import 'package:accident_alert_app/screens/accident_confirmation_screen.dart';
import 'package:accident_alert_app/sensors/alert_audio.dart';
import 'package:accident_alert_app/sensors/impact_location_tracker.dart';
import 'package:accident_alert_app/sensors/impact_simulator.dart';
import 'package:accident_alert_app/services/accident_alert_service.dart';
import 'package:accident_alert_app/services/accident_detection_service.dart';
import 'package:accident_alert_app/services/api_client.dart';
import 'package:accident_alert_app/services/location_service.dart';
import 'package:accident_alert_app/storage/session_store.dart';

import '../helpers/accident_test_data.dart';
import '../helpers/auth_test_data.dart';
import '../helpers/fake_location_source.dart';
import '../helpers/fake_motion_source.dart';

/// The screen under test and everything it renders from.
class Harness {
  Harness({
    required this.controller,
    required this.detection,
    required this.audio,
    required this.motion,
    required this.requests,
  });

  final AccidentConfirmationController controller;
  final AccidentDetectionService detection;
  final SilentAlertAudio audio;
  final FakeMotionSource motion;
  final List<http.Request> requests;

  void dispose() {
    controller.dispose();
    detection.dispose();
  }
}

/// Builds a screen backed by fakes, with a countdown measured in seconds.
Future<Harness> buildHarness(
  Future<http.Response> Function(http.Request request) respond, {
  Duration totalDuration = const Duration(seconds: 3),
}) async {
  final SessionStore sessionStore = SessionStore();
  await sessionStore.save(sampleSession());

  final List<http.Request> requests = <http.Request>[];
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

  final SilentAlertAudio audio = SilentAlertAudio();

  final AccidentConfirmationController controller =
      AccidentConfirmationController(
        detection: detection,
        alertService: AccidentAlertService(
          apiClient: ApiClient(
            sessionStore: sessionStore,
            baseUrl: 'http://10.0.2.2:8081',
            httpClient: MockClient((http.Request request) {
              requests.add(request);
              return respond(request);
            }),
          ),
        ),
        driverId: testDriverId,
        audio: audio,
        totalDuration: totalDuration,
        tickInterval: const Duration(seconds: 1),
      );

  return Harness(
    controller: controller,
    detection: detection,
    audio: audio,
    motion: motion,
    requests: requests,
  );
}

/// Pumps the screen, so the two buttons are actually built and tappable.
Future<void> pumpScreen(
  WidgetTester tester,
  Harness harness, {
  VoidCallback? onFinished,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: AccidentConfirmationScreen(
        controller: harness.controller,
        onFinished: onFinished ?? () {},
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  testWidgets('shows the question, the countdown and both answers', (
    WidgetTester tester,
  ) async {
    final Harness harness = await buildHarness(
      (_) async => http.Response(accidentReportBody(), 201),
    );
    harness.controller.begin(sampleImpact());
    await pumpScreen(tester, harness);

    expect(find.text(AlertAudio.prompt), findsOneWidget);
    expect(find.text("I'M OK"), findsOneWidget);
    expect(find.text('NEED HELP'), findsOneWidget);
    expect(find.text('3'), findsOneWidget, reason: 'the countdown is showing');
    expect(find.text('seconds'), findsOneWidget);

    harness.dispose();
    await harness.motion.close();
  });

  testWidgets('states the severity of the detected impact', (
    WidgetTester tester,
  ) async {
    final Harness harness = await buildHarness(
      (_) async => http.Response(accidentReportBody(), 201),
    );
    harness.controller.begin(sampleImpact(magnitudeG: 22));
    await pumpScreen(tester, harness);

    // The band is shown in the app's own sentence case ('High'), which is what
    // every other severity badge in the app uses. The earlier expectation of a
    // shouted 'HIGH' was asserting a casing the screen has never produced; the
    // substance - that a 22 G impact is reported as high, with its magnitude -
    // is what this pins down.
    expect(
      find.textContaining('High impact detected'),
      findsOneWidget,
      reason: 'a dazed driver needs the severity stated plainly',
    );
    expect(
      find.textContaining('22.00 G'),
      findsOneWidget,
      reason: 'the magnitude is what makes the band believable',
    );

    harness.dispose();
    await harness.motion.close();
  });

  testWidgets("I'M OK cancels: no request, outcome shown, then Done", (
    WidgetTester tester,
  ) async {
    bool finished = false;
    final Harness harness = await buildHarness(
      (_) async => http.Response(accidentReportBody(), 201),
    );
    harness.controller.begin(sampleImpact());
    await pumpScreen(tester, harness, onFinished: () => finished = true);

    await tester.tap(find.text("I'M OK"));
    await tester.pumpAndSettle();

    expect(harness.requests, isEmpty);
    expect(find.text('Cancelled - no alert sent'), findsOneWidget);
    expect(harness.audio.isAlarming, isFalse);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(finished, isTrue);

    harness.dispose();
    await harness.motion.close();
  });

  testWidgets('NEED HELP reports and then shows the outcome', (
    WidgetTester tester,
  ) async {
    final Harness harness = await buildHarness(
      (_) async => http.Response(
        accidentReportBody(
          accident: accidentJson(status: 'ALERT_SENT', alertSent: true),
        ),
        201,
      ),
    );
    harness.controller.begin(sampleImpact());
    await pumpScreen(tester, harness);

    await tester.tap(find.text('NEED HELP'));
    await tester.pumpAndSettle();

    expect(harness.requests, hasLength(1));
    expect(
      harness.requests.single.url.path,
      '/api/accident/report',
      reason: 'the flow must reuse the existing report endpoint',
    );

    // The heading follows the status the backend actually sent. This fixture is
    // ALERT_SENT, the only status that means the contacts were messaged and the
    // ambulance call placed - so this is the case where saying so is true.
    expect(find.text('Emergency alert sent'), findsOneWidget);

    harness.dispose();
    await harness.motion.close();
  });

  testWidgets(
    'a report the server is still holding does not claim an alert went out',
    (WidgetTester tester) async {
      // The default report fixture is CONFIRMING: the row exists and the backend
      // is waiting for an answer, so no contact has been messaged and no call
      // has been placed. Saying "Emergency alert sent" here would be the most
      // dangerous wrong sentence in the app.
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      harness.controller.begin(sampleImpact());
      await pumpScreen(tester, harness);

      await tester.tap(find.text('NEED HELP'));
      await tester.pumpAndSettle();

      expect(harness.requests, hasLength(1));
      expect(find.text('Reported'), findsOneWidget);
      expect(find.text('Emergency alert sent'), findsNothing);
      expect(
        find.textContaining('waiting to hear whether you are OK'),
        findsOneWidget,
        reason: 'the driver has to be told the server is still asking',
      );

      harness.dispose();
      await harness.motion.close();
    },
  );

  testWidgets('a server error is shown as an unknown outcome', (
    WidgetTester tester,
  ) async {
    final Harness harness = await buildHarness(
      (_) async => http.Response(errorBody('Internal server error'), 500),
    );
    harness.controller.begin(sampleImpact());
    await pumpScreen(tester, harness);

    await tester.tap(find.text('NEED HELP'));
    await tester.pumpAndSettle();

    expect(find.text('Outcome unknown'), findsOneWidget);
    expect(
      find.textContaining('Do not send it again from here'),
      findsOneWidget,
      reason: 'a retry could place a second ambulance call',
    );

    harness.dispose();
    await harness.motion.close();
  });

  testWidgets('a refused report is shown as not reported', (
    WidgetTester tester,
  ) async {
    final Harness harness = await buildHarness(
      (_) async => http.Response(errorBody('Bad request'), 400),
    );
    harness.controller.begin(sampleImpact());
    await pumpScreen(tester, harness);

    await tester.tap(find.text('NEED HELP'));
    await tester.pumpAndSettle();

    expect(find.text('Not reported'), findsOneWidget);
    expect(find.text('Emergency alert sent'), findsNothing);

    harness.dispose();
    await harness.motion.close();
  });

  testWidgets('a simulated run is labelled and sends nothing', (
    WidgetTester tester,
  ) async {
    final Harness harness = await buildHarness(
      (_) async => http.Response(accidentReportBody(), 201),
    );

    await harness.detection.start();
    harness.detection.submitSimulatedMotion(
      ImpactSimulator.impact(AccidentSeverity.high),
    );
    harness.controller.begin(harness.detection.latestImpact!);
    await pumpScreen(tester, harness);

    expect(find.textContaining('Test run.'), findsOneWidget);
    expect(
      find.textContaining('Nothing is sent'),
      findsOneWidget,
      reason: 'the rehearsal must say so before a button is pressed',
    );

    await tester.tap(find.text('NEED HELP'));
    await tester.pumpAndSettle();

    expect(harness.requests, isEmpty);
    expect(find.text('Test complete - nothing was sent'), findsOneWidget);

    harness.dispose();
    await harness.motion.close();
  });

  testWidgets('the answers are replaced while the response is in flight', (
    WidgetTester tester,
  ) async {
    // Held open on purpose. A mock that answers immediately resolves the whole
    // flow inside the microtask queue of the tap, so there was never a frame on
    // which the submitting phase existed - which is why this test used to find
    // no spinner at all. A driver on a slow network is the case that matters,
    // and it can only be reproduced by keeping the response pending.
    final Completer<http.Response> pending = Completer<http.Response>();
    final Harness harness = await buildHarness((_) => pending.future);
    harness.controller.begin(sampleImpact());
    await pumpScreen(tester, harness);

    await tester.tap(find.text('NEED HELP'));
    await tester.pump();

    expect(
      find.byType(CircularProgressIndicator),
      findsOneWidget,
      reason: 'the driver must see that the report is being sent',
    );
    expect(
      find.byType(FilledButton),
      findsNothing,
      reason: 'NEED HELP must not stay tappable while a report is in flight',
    );
    expect(
      find.text("I'M OK"),
      findsNothing,
      reason: 'a second answer mid-send could file a second accident',
    );
    expect(
      harness.requests,
      hasLength(1),
      reason: 'the request is genuinely outstanding, not yet answered',
    );

    pending.complete(http.Response(accidentReportBody(), 201));
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Reported'), findsOneWidget);

    harness.dispose();
    await harness.motion.close();
  });

  testWidgets('a double tap on NEED HELP files one report', (
    WidgetTester tester,
  ) async {
    final Completer<http.Response> pending = Completer<http.Response>();
    final Harness harness = await buildHarness((_) => pending.future);
    harness.controller.begin(sampleImpact());
    await pumpScreen(tester, harness);

    await tester.tap(find.text('NEED HELP'));
    await tester.pump();

    // The second tap lands where the buttons were. There is nothing to hit -
    // that is the guard - so it must not produce a second request.
    await tester.tapAt(const Offset(200, 400));
    await tester.pump();

    pending.complete(http.Response(accidentReportBody(), 201));
    await tester.pumpAndSettle();

    expect(
      harness.requests,
      hasLength(1),
      reason: 'a second report could place a second ambulance call',
    );

    harness.dispose();
    await harness.motion.close();
  });
}
