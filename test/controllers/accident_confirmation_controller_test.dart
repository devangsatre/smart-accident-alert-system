import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/controllers/accident_confirmation_controller.dart';
import 'package:accident_alert_app/models/accident_alert_result.dart';
import 'package:accident_alert_app/models/accident_severity.dart';
import 'package:accident_alert_app/models/confirmation_outcome.dart';
import 'package:accident_alert_app/models/confirmation_phase.dart';
import 'package:accident_alert_app/models/detected_impact.dart';
import 'package:accident_alert_app/sensors/alert_audio.dart';
import 'package:accident_alert_app/sensors/impact_location_tracker.dart';
import 'package:accident_alert_app/sensors/impact_simulator.dart';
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

/// The confirmation flow under test, with everything it touches.
class Harness {
  Harness({
    required this.controller,
    required this.detection,
    required this.trigger,
    required this.audio,
    required this.location,
    required this.motion,
    required this.requests,
  });

  final AccidentConfirmationController controller;
  final AccidentDetectionService detection;
  final ConfirmedAccidentTrigger trigger;
  final SilentAlertAudio audio;
  final FakeLocationSource location;
  final FakeMotionSource motion;
  final List<http.Request> requests;

  void dispose() {
    controller.dispose();
    trigger.dispose();
    detection.dispose();
  }
}

/// Builds a flow whose countdown is measured in seconds rather than half a
/// minute, so a test drives the clock instead of waiting on it.
///
/// The report goes to a real [AccidentAlertService] over a mocked HTTP layer,
/// which is what makes "one crash, one request" assertable: the request list is
/// the evidence, and a fake service could not provide it.
Future<Harness> buildHarness(
  Future<http.Response> Function(http.Request request) respond, {
  bool withLocation = true,
  Duration totalDuration = const Duration(seconds: 3),
  Duration voiceInterval = const Duration(seconds: 1),
  int maxVoicePrompts = 3,
}) async {
  final SessionStore sessionStore = SessionStore();
  await sessionStore.save(sampleSession());

  final List<http.Request> requests = <http.Request>[];
  final AccidentAlertService alertService = AccidentAlertService(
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

  final SilentAlertAudio audio = SilentAlertAudio();

  final AccidentConfirmationController controller =
      AccidentConfirmationController(
        detection: detection,
        alertService: alertService,
        driverId: testDriverId,
        audio: audio,
        trigger: trigger,
        totalDuration: totalDuration,
        tickInterval: const Duration(seconds: 1),
        voiceInterval: voiceInterval,
        maxVoicePrompts: maxVoicePrompts,
      );

  return Harness(
    controller: controller,
    detection: detection,
    trigger: trigger,
    audio: audio,
    location: location,
    motion: motion,
    requests: requests,
  );
}

/// Starts monitoring and feeds one impact, returning the recorded accident.
Future<DetectedImpact> detectImpact(Harness harness) async {
  await harness.detection.start();
  await harness.detection.refreshLocation();
  harness.detection.submitAccelerometerSample(
    sampleImpactAt(DateTime.now(), magnitudeG: 9),
  );

  return harness.detection.latestImpact!;
}

/// Runs the countdown to zero, one tick at a time.
void runOutCountdown(Harness harness) {
  for (int i = 0; i < 10 && harness.controller.isAsking; i++) {
    harness.controller.tick();
  }
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('begin', () {
    test('asks the driver, starts the countdown, alarm and prompt', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      harness.detection.start();
      final DetectedImpact impact = sampleImpact();

      harness.controller.begin(impact);

      expect(harness.controller.isAsking, isTrue);
      expect(harness.controller.phase, ConfirmationPhase.asking);
      expect(harness.controller.impact, same(impact));
      expect(harness.controller.remainingSeconds, 3);
      expect(
        harness.audio.alarmStarts,
        1,
        reason: 'the alarm must sound during the confirmation window',
      );
      expect(harness.audio.spoken, <String>[AlertAudio.spokenPrompt]);

      harness.dispose();
      await harness.motion.close();
    });

    test(
      'a second impact mid-countdown does not retarget the question',
      () async {
        final Harness harness = await buildHarness(
          (_) async => http.Response(accidentReportBody(), 201),
        );
        final DetectedImpact first = sampleImpact(magnitudeG: 9);
        final DetectedImpact second = sampleImpact(magnitudeG: 12);

        harness.controller.begin(first);
        harness.controller.begin(second);

        expect(
          harness.controller.impact,
          same(first),
          reason: 'the driver is answering about the crash they just had',
        );

        harness.dispose();
        await harness.motion.close();
      },
    );
  });

  group("I'M OK", () {
    test('sends nothing, silences the alarm and resolves', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      final DetectedImpact impact = await detectImpact(harness);

      harness.controller.begin(impact);
      await harness.controller.confirmOk();

      expect(harness.requests, isEmpty, reason: 'no alert is raised on OK');
      expect(harness.audio.isAlarming, isFalse);
      expect(harness.controller.isResolved, isTrue);
      expect(harness.controller.outcome!.wasCancelledByDriver, isTrue);
      expect(harness.trigger.hasPendingAccident, isFalse);

      harness.dispose();
      await harness.motion.close();
    });
  });

  group('NEED HELP', () {
    test('reports the accident exactly once', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      final DetectedImpact impact = await detectImpact(harness);

      harness.controller.begin(impact);
      await harness.controller.confirmNeedHelp();

      expect(harness.requests, hasLength(1));
      expect(
        harness.requests.single.url.path,
        '/api/accident/report',
        reason: 'the flow must reuse the existing report endpoint',
      );
      expect(harness.controller.outcome!.reportResult!.wasAccepted, isTrue);
      expect(harness.audio.isAlarming, isFalse);

      harness.dispose();
      await harness.motion.close();
    });

    test('a double tap cannot file two reports', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      final DetectedImpact impact = await detectImpact(harness);

      harness.controller.begin(impact);

      // Both taps land before either has finished, which is what a real double
      // tap on a slow network looks like.
      await Future.wait(<Future<void>>[
        harness.controller.confirmNeedHelp(),
        harness.controller.confirmNeedHelp(),
      ]);

      expect(
        harness.requests,
        hasLength(1),
        reason: 'a second report could place a second ambulance call',
      );

      harness.dispose();
      await harness.motion.close();
    });

    test('carries the location the impact was recorded with', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      final DetectedImpact impact = await detectImpact(harness);
      expect(impact.hasLocation, isTrue);

      harness.controller.begin(impact);
      await harness.controller.confirmNeedHelp();

      expect(harness.requests.single.body, contains('"latitude":19.8762'));
      expect(harness.requests.single.body, contains('"longitude":75.3433'));

      harness.dispose();
      await harness.motion.close();
    });

    test('an impact with no GPS is not sent and says why', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
        withLocation: false,
      );

      await harness.detection.start();
      harness.detection.submitAccelerometerSample(
        sampleImpactAt(DateTime.now(), magnitudeG: 9),
      );

      harness.controller.begin(harness.detection.latestImpact!);
      await harness.controller.confirmNeedHelp();

      expect(harness.requests, isEmpty);
      final ConfirmationOutcome outcome = harness.controller.outcome!;
      expect(outcome.reportResult!.isKnownNotToHaveHappened, isTrue);

      harness.dispose();
      await harness.motion.close();
    });

    test('a fix obtained during the countdown is folded into the report', () async {
      // The regression this exists for: the question must not wait for GPS,
      // but an accident detected before the first fix must still be reportable
      // once one arrives. Before the fix in `refreshLocation` attached the
      // late fix, this sent nothing at all - on the one path that matters.
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
        withLocation: false,
      );

      await harness.detection.start();
      harness.detection.submitAccelerometerSample(
        sampleImpactAt(DateTime.now(), magnitudeG: 9),
      );

      final DetectedImpact impact = harness.detection.latestImpact!;
      expect(impact.hasLocation, isFalse);

      // GPS comes good while the countdown is running. The failure is cleared
      // before `begin` asks for a fix, because a request made while a failing
      // attempt is still in flight correctly joins that doomed attempt rather
      // than starting a second one.
      harness.location.fixError = null;
      harness.controller.begin(impact);

      // Awaits whichever fix is in flight - now the successful one.
      await harness.detection.refreshLocation();
      expect(harness.detection.latestImpact!.hasLocation, isTrue);

      await harness.controller.confirmNeedHelp();

      expect(
        harness.requests,
        hasLength(1),
        reason: 'the position arrived, so the accident is now reportable',
      );
      expect(harness.requests.single.body, contains('"latitude":19.8762'));

      harness.dispose();
      await harness.motion.close();
    });
  });

  group('countdown expiry', () {
    test('reports the accident when the driver does not answer', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      final DetectedImpact impact = await detectImpact(harness);

      harness.controller.begin(impact);
      runOutCountdown(harness);
      await Future<void>.delayed(Duration.zero);

      expect(harness.controller.outcome!.answer, ConfirmationAnswer.timeout);
      expect(harness.requests, hasLength(1));

      harness.dispose();
      await harness.motion.close();
    });

    test('answering after expiry does not send a second report', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      final DetectedImpact impact = await detectImpact(harness);

      harness.controller.begin(impact);
      runOutCountdown(harness);
      await Future<void>.delayed(Duration.zero);

      await harness.controller.confirmNeedHelp();

      expect(harness.requests, hasLength(1));

      harness.dispose();
      await harness.motion.close();
    });
  });

  group('voice prompt', () {
    test('repeats on the configured interval and then stops', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
        maxVoicePrompts: 2,
      );
      harness.controller.begin(sampleImpact());

      // One spoken at the start; one when the interval elapses; then the cap.
      for (int i = 0; i < 3; i++) {
        harness.controller.tick();
      }

      expect(harness.audio.spoken, hasLength(2));
      expect(
        harness.audio.spoken.every((s) => s == AlertAudio.spokenPrompt),
        isTrue,
      );

      harness.dispose();
      await harness.motion.close();
    });

    test('stops speaking once the flow resolves', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      final DetectedImpact impact = await detectImpact(harness);

      harness.controller.begin(impact);
      final int spokenBefore = harness.audio.spoken.length;
      await harness.controller.confirmOk();
      harness.controller.tick();

      expect(harness.audio.spoken, hasLength(spokenBefore));

      harness.dispose();
      await harness.motion.close();
    });
  });

  group('lifecycle', () {
    test(
      'suspending the app silences the alarm but keeps the countdown',
      () async {
        final Harness harness = await buildHarness(
          (_) async => http.Response(accidentReportBody(), 201),
        );
        harness.controller.begin(sampleImpact());

        harness.controller.suspendAudio();

        expect(harness.audio.isAlarming, isFalse);
        expect(
          harness.controller.isAsking,
          isTrue,
          reason: 'the driver still needs the window to answer',
        );

        harness.dispose();
        await harness.motion.close();
      },
    );

    test('resuming puts the alarm and the prompt back', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      harness.controller.begin(sampleImpact());
      harness.controller.suspendAudio();
      final int stopsBefore = harness.audio.stops;

      harness.controller.resumeAudio();

      expect(harness.audio.alarmStarts, 2);
      expect(harness.audio.isAlarming, isTrue);
      expect(harness.audio.stops, stopsBefore);

      harness.dispose();
      await harness.motion.close();
    });

    test('cancel stops everything and forgets the flow', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      harness.controller.begin(sampleImpact());

      harness.controller.cancel();

      expect(harness.audio.isAlarming, isFalse);
      expect(harness.controller.phase, ConfirmationPhase.idle);
      expect(harness.controller.impact, isNull);

      harness.dispose();
      await harness.motion.close();
    });

    test('dispose silences the alarm', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      harness.controller.begin(sampleImpact());
      expect(harness.audio.isAlarming, isTrue);

      harness.controller.dispose();
      expect(harness.audio.isAlarming, isFalse);

      harness.trigger.dispose();
      harness.detection.dispose();
      await harness.motion.close();
    });
  });

  group('safe simulation mode', () {
    test('a simulated impact reaches the confirmation screen', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      await harness.detection.start();

      harness.detection.submitSimulatedMotion(
        ImpactSimulator.impact(AccidentSeverity.high),
      );

      final DetectedImpact impact = harness.detection.latestImpact!;
      harness.controller.begin(impact);

      expect(harness.controller.isSimulated, isTrue);
      expect(
        harness.controller.impact!.severity,
        AccidentSeverity.high,
        reason: 'the simulation runs through the real detector',
      );

      harness.dispose();
      await harness.motion.close();
    });

    test(
      'NEED HELP on a simulation sends nothing and makes no sound',
      () async {
        final Harness harness = await buildHarness(
          (_) async => http.Response(accidentReportBody(), 201),
        );
        await harness.detection.start();

        harness.detection.submitSimulatedMotion(
          ImpactSimulator.impact(AccidentSeverity.high),
        );

        harness.controller.begin(harness.detection.latestImpact!);

        expect(
          harness.audio.alarmStarts,
          0,
          reason: 'a rehearsal must not make noise',
        );
        expect(harness.audio.spoken, isEmpty);

        await harness.controller.confirmNeedHelp();

        expect(
          harness.requests,
          isEmpty,
          reason: 'a test button must never reach the network',
        );
        expect(harness.controller.outcome!.isSimulated, isTrue);

        harness.dispose();
        await harness.motion.close();
      },
    );

    test('countdown expiry on a simulation sends nothing', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(accidentReportBody(), 201),
      );
      await harness.detection.start();

      harness.detection.submitSimulatedMotion(
        ImpactSimulator.freeFallThenImpact(AccidentSeverity.low),
      );

      harness.controller.begin(harness.detection.latestImpact!);
      runOutCountdown(harness);
      await Future<void>.delayed(Duration.zero);

      expect(harness.requests, isEmpty);

      harness.dispose();
      await harness.motion.close();
    });
  });

  group('API outcomes', () {
    test('a server error is reported as unknown and never retried', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(errorBody('Internal server error'), 500),
      );
      final DetectedImpact impact = await detectImpact(harness);

      harness.controller.begin(impact);
      await harness.controller.confirmNeedHelp();

      final AccidentAlertResult result =
          harness.controller.outcome!.reportResult!;
      expect(result.isUnknown, isTrue);
      expect(harness.controller.outcome!.isOutcomeUnknown, isTrue);

      // Answering again must not resend: the flow is finished.
      await harness.controller.confirmNeedHelp();
      expect(harness.requests, hasLength(1));

      harness.dispose();
      await harness.motion.close();
    });

    test('a refused report is known not to have happened', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(errorBody('Bad request'), 400),
      );
      final DetectedImpact impact = await detectImpact(harness);

      harness.controller.begin(impact);
      await harness.controller.confirmNeedHelp();

      expect(
        harness.controller.outcome!.reportResult!.isKnownNotToHaveHappened,
        isTrue,
      );

      harness.dispose();
      await harness.motion.close();
    });

    test('a transport failure is reported as unknown', () async {
      final Harness harness = await buildHarness(
        (_) async => throw http.ClientException('connection refused'),
      );
      final DetectedImpact impact = await detectImpact(harness);

      harness.controller.begin(impact);
      await harness.controller.confirmNeedHelp();

      expect(
        harness.controller.outcome!.reportResult!.isUnknown,
        isTrue,
        reason: 'the request may have reached the server before it dropped',
      );

      harness.dispose();
      await harness.motion.close();
    });
  });
}
