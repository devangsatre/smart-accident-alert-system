import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/accident_severity.dart';
import 'package:accident_alert_app/models/detected_impact.dart';
import 'package:accident_alert_app/models/impact_sample.dart';
import 'package:accident_alert_app/sensors/accident_detector.dart';
import 'package:accident_alert_app/sensors/impact_simulator.dart';
import 'package:accident_alert_app/utils/app_config.dart';

/// Feeds a simulated set through a real detector, returning the last impact.
///
/// The point of these tests is that the simulation is *not* a stub: it has to
/// survive the real thresholds, free-fall accumulation and cooldown, or the
/// screen's test buttons would prove nothing about the detector.
DetectedImpact? runThrough(SimulatedMotion motion) {
  final AccidentDetector detector = AccidentDetector()..start();
  DetectedImpact? last;

  for (final ImpactSample sample in motion.accelerometerSamples) {
    last = detector.acceptImpactSample(sample) ?? last;
  }

  return last;
}

void main() {
  group('impact()', () {
    test('produces a resting reading then a spike', () {
      final SimulatedMotion motion = ImpactSimulator.impact(
        AccidentSeverity.medium,
      );

      expect(motion.accelerometerSamples.length, 2);
      expect(
        motion.accelerometerSamples.first.magnitudeG,
        closeTo(ImpactSimulator.atRestMagnitudeG, 1e-9),
      );
    });

    test('the resting reading is below the trigger', () {
      final SimulatedMotion motion = ImpactSimulator.impact(
        AccidentSeverity.high,
      );

      expect(
        motion.accelerometerSamples.first.magnitudeG,
        lessThan(AppConfig.impactTriggerThresholdG),
      );
    });

    test('the spike is exactly the magnitude asked for', () {
      for (final AccidentSeverity severity in AccidentSeverity.values) {
        final SimulatedMotion motion = ImpactSimulator.impact(severity);

        expect(
          motion.accelerometerSamples.last.magnitudeG,
          closeTo(ImpactSimulator.magnitudeGFor(severity), 1e-9),
        );
      }
    });

    test('drives a LOW impact out of the detector', () {
      final DetectedImpact? impact = runThrough(
        ImpactSimulator.impact(AccidentSeverity.low),
      );

      expect(impact, isNotNull);
      expect(impact!.severity, AccidentSeverity.low);
      expect(impact.freeFallDetected, isFalse);
    });

    test('drives a MEDIUM impact out of the detector', () {
      final DetectedImpact? impact = runThrough(
        ImpactSimulator.impact(AccidentSeverity.medium),
      );

      expect(impact!.severity, AccidentSeverity.medium);
    });

    test('drives a HIGH impact out of the detector', () {
      final DetectedImpact? impact = runThrough(
        ImpactSimulator.impact(AccidentSeverity.high),
      );

      expect(impact!.severity, AccidentSeverity.high);
    });

    test('leaves the simulated impact unflagged as a fall', () {
      final DetectedImpact? impact = runThrough(
        ImpactSimulator.impact(AccidentSeverity.high),
      );

      expect(
        impact!.freeFallDetected,
        isFalse,
        reason: 'there is no fall in this shape, so nothing should be flagged',
      );
    });
  });

  group('freeFallThenImpact()', () {
    test('produces a resting reading, a sustained fall, then the spike', () {
      final SimulatedMotion motion = ImpactSimulator.freeFallThenImpact(
        AccidentSeverity.medium,
      );

      // Rest, the fall, the landing.
      expect(motion.accelerometerSamples.length, greaterThan(2));
      expect(
        motion.accelerometerSamples.first.magnitudeG,
        closeTo(ImpactSimulator.atRestMagnitudeG, 1e-9),
      );

      final List<ImpactSample> fall = motion.accelerometerSamples.sublist(
        1,
        motion.accelerometerSamples.length - 1,
      );

      for (final ImpactSample sample in fall) {
        expect(
          sample.magnitudeG,
          closeTo(ImpactSimulator.freeFallMagnitudeG, 1e-9),
          reason: 'every airborne reading should be under the fall threshold',
        );
      }
    });

    test('the fall lasts at least the configured minimum', () {
      final SimulatedMotion motion = ImpactSimulator.freeFallThenImpact(
        AccidentSeverity.low,
      );

      final int fallSamples = motion.accelerometerSamples.length - 2;
      final Duration fallDuration =
          AppConfig.accelerometerSamplingPeriod * fallSamples;

      expect(
        fallDuration,
        greaterThanOrEqualTo(AppConfig.freeFallMinimumDuration),
        reason: 'a shorter fall would not latch, and the button would lie',
      );
    });

    test('drives an impact that is flagged as a possible dropped phone', () {
      final DetectedImpact? impact = runThrough(
        ImpactSimulator.freeFallThenImpact(AccidentSeverity.low),
      );

      expect(impact, isNotNull);
      expect(impact!.freeFallDetected, isTrue);
      expect(
        impact.falsePositive.suspected,
        isTrue,
        reason: 'the fall alone should reach the suspicion threshold',
      );
    });

    test('still classifies severity from the impact magnitude', () {
      final DetectedImpact? impact = runThrough(
        ImpactSimulator.freeFallThenImpact(AccidentSeverity.high),
      );

      expect(impact!.severity, AccidentSeverity.high);
    });
  });

  group('the simulated set', () {
    test('carries a gyroscope reading for the impact to record', () {
      final SimulatedMotion motion = ImpactSimulator.impact(
        AccidentSeverity.medium,
      );

      expect(motion.rotationSample.capturedAt, isNotNull);
    });

    test('stamps the impact on the same axis so magnitudes stay exact', () {
      // Everything on z is what makes `magnitudeG` exactly the requested value,
      // which is what keeps an assertion readable.
      final SimulatedMotion motion = ImpactSimulator.impact(
        AccidentSeverity.high,
      );

      for (final ImpactSample sample in motion.accelerometerSamples) {
        expect(sample.x, 0);
        expect(sample.y, 0);
      }
    });

    test('honours a caller-supplied start time', () {
      final DateTime start = DateTime(2026, 9, 23, 21, 30);
      final SimulatedMotion motion = ImpactSimulator.impact(
        AccidentSeverity.low,
        startedAt: start,
      );

      expect(motion.accelerometerSamples.first.capturedAt, start);
    });
  });

  group('magnitudeGFor', () {
    test('stays inside its band rather than on a threshold', () {
      // A value exactly on a boundary would test the comparison operator rather
      // than the band; the boundaries are covered by the severity tests.
      expect(
        ImpactSimulator.magnitudeGFor(AccidentSeverity.low),
        lessThan(AppConfig.mediumImpactThresholdG),
      );
      expect(
        ImpactSimulator.magnitudeGFor(AccidentSeverity.medium),
        inInclusiveRange(
          AppConfig.mediumImpactThresholdG,
          AppConfig.highImpactThresholdG - 0.001,
        ),
      );
      expect(
        ImpactSimulator.magnitudeGFor(AccidentSeverity.high),
        greaterThanOrEqualTo(AppConfig.highImpactThresholdG),
      );
    });

    test('every simulated magnitude is above the detector trigger', () {
      for (final AccidentSeverity severity in AccidentSeverity.values) {
        expect(
          ImpactSimulator.magnitudeGFor(severity),
          greaterThanOrEqualTo(AppConfig.impactTriggerThresholdG),
        );
      }
    });
  });
}
