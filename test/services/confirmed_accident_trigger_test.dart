import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/sensors/impact_location_tracker.dart';
import 'package:accident_alert_app/sensors/location_source.dart';
import 'package:accident_alert_app/services/accident_detection_service.dart';
import 'package:accident_alert_app/services/confirmed_accident_trigger.dart';
import 'package:accident_alert_app/services/location_service.dart';
import 'package:accident_alert_app/utils/app_config.dart';

import '../helpers/fake_location_source.dart';
import '../helpers/fake_motion_source.dart';

/// The trigger plus the detection service it watches.
class Harness {
  Harness({
    required this.detection,
    required this.motion,
    required this.trigger,
  });

  final AccidentDetectionService detection;
  final FakeMotionSource motion;
  final ConfirmedAccidentTrigger trigger;
}

Harness buildHarness({bool withLocation = true}) {
  final FakeMotionSource motion = FakeMotionSource();
  final FakeLocationSource location = FakeLocationSource();
  final LocationService locationService = LocationService(source: location);

  if (!withLocation) {
    location.fixError = const LocationUnavailableException('no fix');
  }

  final AccidentDetectionService detection = AccidentDetectionService(
    motionSource: motion,
    locationService: locationService,
    locationTracker: ImpactLocationTracker(
      locationService: locationService,
      pollInterval: const Duration(hours: 1),
      postImpactWindow: Duration.zero,
    ),
  );

  return Harness(
    detection: detection,
    motion: motion,
    trigger: ConfirmedAccidentTrigger(detection: detection),
  );
}

/// Feeds one impact into the detector, as the simulation buttons do.
///
/// [at] defaults to now. A test that needs a second, genuinely separate impact
/// must advance it past `AppConfig.impactCooldown`: the detector times its
/// cooldown from the samples' own timestamps, so two impacts sharing a wall
/// clock instant are one crash as far as it is concerned.
void feedImpact(Harness harness, {double magnitudeG = 9, DateTime? at}) {
  harness.detection.submitAccelerometerSample(
    sampleImpactAt(at ?? DateTime.now(), magnitudeG: magnitudeG),
  );
}

void main() {
  late Harness harness;

  setUp(() => harness = buildHarness());

  tearDown(() async {
    harness.trigger.dispose();
    harness.detection.dispose();
    await harness.motion.close();
  });

  group('nothing pending', () {
    test('is not pending before anything is detected', () {
      expect(harness.trigger.hasPendingAccident, isFalse);
      expect(harness.trigger.pendingImpact, isNull);
      expect(harness.trigger.blockingReason, isNull);
    });
  });

  group('an impact', () {
    test('becomes a pending, reportable accident', () async {
      await harness.detection.start();
      // Take a fix first so the impact carries a position.
      await harness.detection.refreshLocation();

      feedImpact(harness);

      expect(harness.trigger.hasPendingAccident, isTrue);
      expect(harness.trigger.canReportPendingAccident, isTrue);
      expect(harness.trigger.blockingReason, isNull);
    });

    test('is pending but not reportable with no GPS fix', () async {
      final Harness local = buildHarness(withLocation: false);
      addTearDown(() async {
        local.trigger.dispose();
        local.detection.dispose();
        await local.motion.close();
      });

      await local.detection.start();
      feedImpact(local);

      expect(local.trigger.hasPendingAccident, isTrue);
      expect(local.trigger.canReportPendingAccident, isFalse);
      expect(local.trigger.blockingReason, contains('no GPS position'));
    });

    test('notifies listeners when it appears', () async {
      await harness.detection.start();

      int notifications = 0;
      void listener() => notifications++;
      harness.trigger.addListener(listener);
      addTearDown(() => harness.trigger.removeListener(listener));

      feedImpact(harness);

      expect(notifications, greaterThan(0));
    });
  });

  group('acknowledgement', () {
    test('clears the pending accident', () async {
      await harness.detection.start();
      await harness.detection.refreshLocation();
      feedImpact(harness);

      harness.trigger.acknowledgePendingImpact();

      expect(harness.trigger.hasPendingAccident, isFalse);
    });

    test('does not re-offer the same impact after enrichment', () async {
      // The detection service re-publishes the same impact when the post-impact
      // speed arrives. That is the same accident and must not be offered again.
      await harness.detection.start();
      await harness.detection.refreshLocation();
      feedImpact(harness);

      harness.trigger.acknowledgePendingImpact();

      // A location refresh re-notifies the detection service, which the trigger
      // observes - but the acknowledged impact is unchanged.
      await harness.detection.refreshLocation();

      expect(harness.trigger.hasPendingAccident, isFalse);
    });

    test(
      'a new impact is offered after the previous one was acknowledged',
      () async {
        await harness.detection.start();
        await harness.detection.refreshLocation();
        feedImpact(harness);
        harness.trigger.acknowledgePendingImpact();

        // A second impact after the cooldown is a genuinely new accident. Its
        // timestamp has to clear the detector's cooldown, or the detector
        // treats it as the same crash ringing rather than a fresh one.
        feedImpact(
          harness,
          magnitudeG: 20,
          at: DateTime.now().add(
            AppConfig.impactCooldown + AppConfig.accelerometerSamplingPeriod,
          ),
        );

        expect(harness.trigger.hasPendingAccident, isTrue);
      },
    );

    test('resetting forgets the acknowledgement', () async {
      await harness.detection.start();
      await harness.detection.refreshLocation();
      feedImpact(harness);
      harness.trigger.acknowledgePendingImpact();
      expect(harness.trigger.hasPendingAccident, isFalse);

      harness.trigger.reset();

      expect(harness.trigger.hasPendingAccident, isTrue);
    });
  });

  group('dispose', () {
    test('stops listening without throwing', () async {
      final Harness local = buildHarness();
      await local.detection.start();

      local.trigger.dispose();

      // A sample after disposal must not reach a disposed notifier.
      feedImpact(local);

      await local.motion.close();
      local.detection.dispose();
    });
  });
}
