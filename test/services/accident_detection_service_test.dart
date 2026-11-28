import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/accident_severity.dart';
import 'package:accident_alert_app/models/detected_impact.dart';
import 'package:accident_alert_app/models/detection_state.dart';
import 'package:accident_alert_app/models/impact_sample.dart';
import 'package:accident_alert_app/models/location_sample.dart';
import 'package:accident_alert_app/sensors/impact_location_tracker.dart';
import 'package:accident_alert_app/sensors/impact_simulator.dart';
import 'package:accident_alert_app/sensors/location_source.dart';
import 'package:accident_alert_app/sensors/motion_source.dart';
import 'package:accident_alert_app/services/accident_detection_service.dart';
import 'package:accident_alert_app/services/location_service.dart';
import 'package:accident_alert_app/utils/app_config.dart';

import '../helpers/fake_location_source.dart';
import '../helpers/fake_motion_source.dart';

/// The service under test with every collaborator it was wired to.
class Harness {
  Harness({
    required this.service,
    required this.motion,
    required this.location,
    required this.tracker,
  });

  final AccidentDetectionService service;
  final FakeMotionSource motion;
  final FakeLocationSource location;
  final ImpactLocationTracker tracker;
}

/// Builds a service whose timers never hold the test open.
///
/// The poll interval is an hour so no second fix is ever taken, and the
/// post-impact window is zero so a post-impact sample needs no waiting. Both are
/// injectable precisely so a test does not have to sit through real seconds.
Harness buildHarness() {
  final FakeMotionSource motion = FakeMotionSource();
  final FakeLocationSource location = FakeLocationSource();
  final LocationService locationService = LocationService(source: location);

  final ImpactLocationTracker tracker = ImpactLocationTracker(
    locationService: locationService,
    pollInterval: const Duration(hours: 1),
    postImpactWindow: Duration.zero,
  );

  return Harness(
    service: AccidentDetectionService(
      motionSource: motion,
      locationService: locationService,
      locationTracker: tracker,
    ),
    motion: motion,
    location: location,
    tracker: tracker,
  );
}

/// Lets queued stream events be delivered.
///
/// A broadcast controller delivers asynchronously, so an assertion made in the
/// same turn as `emitImpact` would run before the listener ever saw the event.
Future<void> flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  late Harness harness;

  setUp(() => harness = buildHarness());

  tearDown(() async {
    harness.service.dispose();
    await harness.motion.close();
  });

  group('start', () {
    test('begins monitoring and subscribes once to each sensor', () async {
      expect(harness.service.isMonitoring, isFalse);

      await harness.service.start();

      expect(harness.service.isMonitoring, isTrue);
      expect(harness.service.state, DetectionState.monitoring);
      expect(harness.motion.accelerometerStreamRequests, 1);
      expect(harness.motion.gyroscopeStreamRequests, 1);
    });

    test('clears any error left from a previous session', () async {
      harness.motion.accelerometerUnavailable =
          const MotionUnavailableException('no accelerometer');

      await harness.service.start();
      expect(harness.service.accelerometerError, 'no accelerometer');

      harness.motion.accelerometerUnavailable = null;
      await harness.service.stop();
      await harness.service.start();

      expect(
        harness.service.accelerometerError,
        isNull,
        reason: 'a fresh session must not inherit the previous failure',
      );
    });

    test(
      'is idempotent: a second start makes no second subscription',
      () async {
        await harness.service.start();
        await harness.service.start();

        expect(harness.motion.accelerometerStreamRequests, 1);
        expect(harness.motion.gyroscopeStreamRequests, 1);
      },
    );

    test('a second start does not double-count an impact', () async {
      await harness.service.start();
      await harness.service.start();

      harness.motion.emitImpact(sampleImpactAt(DateTime.now(), magnitudeG: 9));
      await flush();

      expect(
        harness.service.impactCount,
        1,
        reason: 'two live subscriptions would count the same sample twice',
      );
    });
  });

  group('stop', () {
    test('ends monitoring', () async {
      await harness.service.start();
      await harness.service.stop();

      expect(harness.service.isMonitoring, isFalse);
      expect(harness.service.state, DetectionState.stopped);
    });

    test('does nothing when not monitoring', () async {
      await harness.service.stop();

      expect(harness.service.isMonitoring, isFalse);
      expect(harness.motion.accelerometerStreamRequests, 0);
    });

    test('ignores samples that arrive after it', () async {
      await harness.service.start();
      await harness.service.stop();

      harness.motion.emitImpact(sampleImpactAt(DateTime.now(), magnitudeG: 20));
      await flush();

      expect(harness.service.impactCount, 0);
      expect(harness.service.latestImpact, isNull);
    });

    test('keeps the impact and the count', () async {
      await harness.service.start();
      harness.service.submitAccelerometerSample(
        sampleImpactAt(DateTime.now(), magnitudeG: 9),
      );

      await harness.service.stop();

      expect(harness.service.impactCount, 1);
      expect(harness.service.latestImpact, isNotNull);
    });
  });

  group('restart', () {
    test('leaves exactly one live subscription', () async {
      await harness.service.start();
      await harness.service.stop();
      await harness.service.start();

      harness.motion.emitImpact(sampleImpactAt(DateTime.now(), magnitudeG: 9));
      await flush();

      expect(
        harness.service.impactCount,
        1,
        reason: 'the stopped session must not still be feeding the detector',
      );
      expect(harness.motion.accelerometerStreamRequests, 2);
    });

    test('begins a clean session', () async {
      await harness.service.start();
      await harness.service.stop();
      await harness.service.start();

      // A sample at the trigger right after a restart must be accepted, so no
      // cooldown can have survived the stop.
      harness.motion.emitImpact(
        sampleImpactAt(
          DateTime.now(),
          magnitudeG: AppConfig.impactTriggerThresholdG,
        ),
      );
      await flush();

      expect(harness.service.impactCount, 1);
    });
  });

  group('submitting samples', () {
    test('a simulated impact becomes the latest impact', () async {
      await harness.service.start();

      harness.service.submitAccelerometerSample(
        sampleImpactAt(DateTime.now(), magnitudeG: 9),
      );

      final DetectedImpact? impact = harness.service.latestImpact;

      expect(impact, isNotNull);
      expect(impact!.severity, AccidentSeverity.medium);
      expect(harness.service.impactCount, 1);
    });

    test('a reading below the trigger only updates the readout', () async {
      await harness.service.start();

      final ImpactSample quiet = sampleImpactAt(DateTime.now(), magnitudeG: 1);
      harness.service.submitAccelerometerSample(quiet);

      expect(harness.service.latestAccelerometer, same(quiet));
      expect(harness.service.latestImpact, isNull);
      expect(harness.service.impactCount, 0);
    });

    test('a rotation reading is recorded without deciding anything', () async {
      await harness.service.start();

      harness.service.submitRotationSample(sampleRotationAt(DateTime.now()));

      expect(harness.service.latestRotation, isNotNull);
      expect(harness.service.impactCount, 0);
    });

    test('attaches the gyroscope reading to the next impact', () async {
      await harness.service.start();

      harness.service.submitRotationSample(sampleRotationAt(DateTime.now()));
      harness.service.submitAccelerometerSample(
        sampleImpactAt(DateTime.now(), magnitudeG: 9),
      );

      expect(harness.service.latestImpact!.gyroscope, isNotNull);
    });

    test('a simulated dropped phone is flagged on the record', () async {
      await harness.service.start();

      final SimulatedMotion motion = ImpactSimulator.freeFallThenImpact(
        AccidentSeverity.low,
      );

      harness.service.submitRotationSample(motion.rotationSample);
      for (final ImpactSample sample in motion.accelerometerSamples) {
        harness.service.submitAccelerometerSample(sample);
      }

      final DetectedImpact impact = harness.service.latestImpact!;

      expect(impact.freeFallDetected, isTrue);
      expect(impact.falsePositive.suspected, isTrue);
    });

    test('notifies listeners when an impact is detected', () async {
      await harness.service.start();

      int notifications = 0;
      void listener() => notifications++;

      harness.service.addListener(listener);
      addTearDown(() => harness.service.removeListener(listener));

      harness.service.submitAccelerometerSample(
        sampleImpactAt(DateTime.now(), magnitudeG: 9),
      );

      expect(notifications, greaterThan(0));
    });
  });

  group('location context', () {
    test('an impact carries the fix the tracker holds', () async {
      await harness.service.start();

      harness.location.fix = sampleLocationSample(speedKmh: 50);
      await harness.service.refreshLocation();

      harness.service.submitAccelerometerSample(
        sampleImpactAt(DateTime.now(), magnitudeG: 9),
      );

      final DetectedImpact impact = harness.service.latestImpact!;

      expect(impact.location, isNotNull);
      expect(impact.preImpactSpeedKmh, 50);
      expect(impact.hasLocation, isTrue);
    });

    test('an impact with no GPS still records, with no location', () async {
      harness.location.fixError = const LocationUnavailableException('no fix');

      await harness.service.start();
      harness.service.submitAccelerometerSample(
        sampleImpactAt(DateTime.now(), magnitudeG: 9),
      );

      final DetectedImpact impact = harness.service.latestImpact!;

      expect(impact.hasLocation, isFalse);
      expect(impact.preImpactSpeedKmh, isNull);
    });

    test('exposes the cached fix and speed for the screen', () async {
      harness.location.fix = sampleLocationSample(speedKmh: 42);
      await harness.service.refreshLocation();

      final LocationSample? fix = harness.service.locationFix;

      expect(fix, isNotNull);
      expect(harness.service.currentSpeedKmh, 42);
    });
  });

  group('clearLastImpact', () {
    test('forgets the record but keeps the tally', () async {
      await harness.service.start();
      harness.service.submitAccelerometerSample(
        sampleImpactAt(DateTime.now(), magnitudeG: 9),
      );

      harness.service.clearLastImpact();

      expect(harness.service.latestImpact, isNull);
      expect(
        harness.service.impactCount,
        1,
        reason: 'the count is a record of what happened, not view state',
      );
    });

    test('is safe when nothing has been detected', () {
      expect(harness.service.clearLastImpact, returnsNormally);
      expect(harness.service.latestImpact, isNull);
    });
  });

  group('sensor failures', () {
    test(
      'a missing accelerometer is reported in the adapter\'s words',
      () async {
        harness.motion.accelerometerUnavailable =
            const MotionUnavailableException(
              'This device has no accelerometer.',
            );

        await harness.service.start();

        expect(
          harness.service.accelerometerError,
          'This device has no accelerometer.',
        );
      },
    );

    test('an unexpected failure gets a plain-language message', () async {
      harness.motion.accelerometerUnavailable = StateError('channel missing');

      await harness.service.start();

      expect(harness.service.accelerometerError, isNotNull);
      expect(harness.service.accelerometerError, contains('accelerometer'));
    });

    test('a stream error mid-session is reported', () async {
      await harness.service.start();

      harness.motion.failAccelerometer(
        const MotionUnavailableException('The accelerometer stopped.'),
      );
      await flush();

      expect(harness.service.accelerometerError, 'The accelerometer stopped.');
    });

    test('a missing gyroscope does not stop detection', () async {
      harness.motion.gyroscopeUnavailable = const MotionUnavailableException(
        'This device has no gyroscope.',
      );

      await harness.service.start();

      expect(harness.service.gyroscopeError, isNotNull);
      expect(
        harness.service.accelerometerError,
        isNull,
        reason: 'losing the gyroscope degrades the record, not the detection',
      );

      harness.service.submitAccelerometerSample(
        sampleImpactAt(DateTime.now(), magnitudeG: 9),
      );

      expect(harness.service.impactCount, 1);
    });

    test('a gyroscope error leaves the accelerometer alone', () async {
      await harness.service.start();

      harness.motion.failGyroscope(
        const MotionUnavailableException('The gyroscope stopped.'),
      );
      await flush();

      expect(harness.service.gyroscopeError, 'The gyroscope stopped.');
      expect(harness.service.accelerometerError, isNull);
      expect(harness.service.isMonitoring, isTrue);
    });

    test('a late failure from a stopped session is ignored', () async {
      // The sensor errors on its way out while the session is being cancelled.
      // Reporting it would show a fresh, working session as broken.
      await harness.service.start();
      await harness.service.stop();

      harness.motion.failAccelerometer(
        const MotionUnavailableException('Too late.'),
      );
      await flush();

      expect(harness.service.accelerometerError, isNull);
    });
  });

  group('dispose', () {
    test('stops monitoring and survives a sample arriving after it', () async {
      final Harness local = buildHarness();

      await local.service.start();
      expect(local.service.isMonitoring, isTrue);

      local.service.dispose();

      // A sample after disposal must not reach a disposed notifier - doing so
      // would throw out of the stream callback.
      local.motion.emitImpact(sampleImpactAt(DateTime.now(), magnitudeG: 20));
      await flush();

      await local.motion.close();
    });

    test('is safe when monitoring never started', () async {
      final Harness local = buildHarness();

      expect(local.service.dispose, returnsNormally);

      await local.motion.close();
    });
  });
}
