import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/accident_severity.dart';
import 'package:accident_alert_app/models/detected_impact.dart';
import 'package:accident_alert_app/models/detection_state.dart';
import 'package:accident_alert_app/models/impact_sample.dart';
import 'package:accident_alert_app/models/rotation_sample.dart';
import 'package:accident_alert_app/sensors/accident_detector.dart';
import 'package:accident_alert_app/utils/app_config.dart';

import '../helpers/fake_motion_source.dart';

/// The sampling step every synthetic sequence is built on.
///
/// Taken from `AppConfig` rather than hard-coded: the free-fall timing is only
/// correct if the samples are spaced the way a real stream spaces them, and a
/// literal here would silently stop testing that the moment the period changed.
const Duration step = AppConfig.accelerometerSamplingPeriod;

/// A moment to hang the sequences off, so timestamps read as offsets.
final DateTime start = DateTime(2026, 9, 23, 21, 0, 0);

/// Builds [count] readings spaced [step] apart at [magnitudeG].
List<ImpactSample> readings(
  int count, {
  required double magnitudeG,
  Duration spacing = step,
  DateTime? from,
}) {
  final DateTime origin = from ?? start;
  return List<ImpactSample>.generate(
    count,
    (int index) =>
        sampleImpactAt(origin.add(spacing * index), magnitudeG: magnitudeG),
  );
}

/// Feeds every reading to [detector], returning the last impact it accepted.
DetectedImpact? feed(AccidentDetector detector, List<ImpactSample> samples) {
  DetectedImpact? last;
  for (final ImpactSample sample in samples) {
    last = detector.acceptImpactSample(sample) ?? last;
  }
  return last;
}

void main() {
  group('a stopped detector', () {
    test('consumes nothing', () {
      final AccidentDetector detector = AccidentDetector();

      final DetectedImpact? impact = detector.acceptImpactSample(
        sampleImpactAt(start, magnitudeG: 20),
      );

      expect(impact, isNull);
      expect(detector.state, DetectionState.stopped);
      expect(detector.impactCount, 0);
    });

    test('ignores readings that arrive after stop', () {
      final AccidentDetector detector = AccidentDetector()
        ..start()
        ..stop();

      expect(
        detector.acceptImpactSample(sampleImpactAt(start, magnitudeG: 20)),
        isNull,
      );
      expect(detector.impactCount, 0);
    });
  });

  group('impact acceptance', () {
    test('ignores a reading below the trigger threshold', () {
      final AccidentDetector detector = AccidentDetector()..start();

      final DetectedImpact? impact = detector.acceptImpactSample(
        sampleImpactAt(
          start,
          magnitudeG: AppConfig.impactTriggerThresholdG - 0.1,
        ),
      );

      expect(impact, isNull);
      expect(detector.impactCount, 0);
      expect(detector.state, DetectionState.monitoring);
    });

    test('accepts a reading exactly on the trigger threshold', () {
      final AccidentDetector detector = AccidentDetector()..start();

      final DetectedImpact? impact = detector.acceptImpactSample(
        sampleImpactAt(start, magnitudeG: AppConfig.impactTriggerThresholdG),
      );

      expect(impact, isNotNull);
      expect(detector.impactCount, 1);
    });

    test('reports the magnitude it was given', () {
      final AccidentDetector detector = AccidentDetector()..start();

      final DetectedImpact impact = detector.acceptImpactSample(
        sampleImpactAt(start, magnitudeG: 9),
      )!;

      expect(impact.impactMagnitudeG, closeTo(9, 1e-9));
      expect(impact.detectedAt, start);
      expect(impact.accelerometer.capturedAt, start);
    });

    test('counts each accepted impact', () {
      final AccidentDetector detector = AccidentDetector()..start();

      feed(detector, readings(1, magnitudeG: 9));
      feed(
        detector,
        readings(
          1,
          magnitudeG: 9,
          from: start.add(AppConfig.impactCooldown + step),
        ),
      );

      expect(detector.impactCount, 2);
    });
  });

  group('severity', () {
    test('a low-severity impact is accepted and classified LOW', () {
      final AccidentDetector detector = AccidentDetector()..start();

      final DetectedImpact impact = detector.acceptImpactSample(
        sampleImpactAt(start, magnitudeG: 3.5),
      )!;

      expect(impact.severity, AccidentSeverity.low);
    });

    test('a medium-severity impact is classified MEDIUM', () {
      final AccidentDetector detector = AccidentDetector()..start();

      expect(
        detector
            .acceptImpactSample(sampleImpactAt(start, magnitudeG: 9))!
            .severity,
        AccidentSeverity.medium,
      );
    });

    test('a high-severity impact is classified HIGH', () {
      final AccidentDetector detector = AccidentDetector()..start();

      expect(
        detector
            .acceptImpactSample(sampleImpactAt(start, magnitudeG: 22))!
            .severity,
        AccidentSeverity.high,
      );
    });

    test('classifies from the magnitude, not from the trigger', () {
      // Just over the detector's trigger is still LOW: the trigger exists so a
      // low-severity crash is seen at all, not so it is graded up.
      final AccidentDetector detector = AccidentDetector()..start();

      final DetectedImpact impact = detector.acceptImpactSample(
        sampleImpactAt(start, magnitudeG: AppConfig.impactTriggerThresholdG),
      )!;

      expect(impact.severity, AccidentSeverity.low);
      expect(
        impact.impactMagnitudeG,
        lessThan(AppConfig.mediumImpactThresholdG),
      );
    });
  });

  group('gyroscope', () {
    test('attaches the most recent rotation to the impact', () {
      final AccidentDetector detector = AccidentDetector()..start();
      final RotationSample rotation = sampleRotationAt(start);
      detector.observeRotation(rotation);

      final DetectedImpact impact = detector.acceptImpactSample(
        sampleImpactAt(start.add(step), magnitudeG: 9),
      )!;

      expect(impact.gyroscope, same(rotation));
    });

    test('records no rotation when none had arrived', () {
      final AccidentDetector detector = AccidentDetector()..start();

      final DetectedImpact impact = detector.acceptImpactSample(
        sampleImpactAt(start, magnitudeG: 9),
      )!;

      expect(impact.gyroscope, isNull);
    });

    test('ignores rotation once stopped', () {
      final AccidentDetector detector = AccidentDetector()..start();
      final RotationSample rotation = sampleRotationAt(start);
      detector.observeRotation(rotation);

      detector.stop();

      expect(detector.latestRotation, same(rotation));

      final RotationSample later = sampleRotationAt(start.add(step));
      detector.observeRotation(later);

      expect(detector.latestRotation, same(rotation));
    });
  });

  group('free-fall', () {
    /// The number of low readings that add up to exactly the minimum duration.
    ///
    /// The first reading is measured against the sampling period, so the count
    /// is the minimum divided by that period rather than one less than it.
    final int enough =
        AppConfig.freeFallMinimumDuration.inMicroseconds ~/ step.inMicroseconds;

    test('a brief dip is not treated as a fall', () {
      final AccidentDetector detector = AccidentDetector()..start();

      // One reading under the threshold: sensor noise, not a phone in the air.
      feed(detector, readings(1, magnitudeG: 0.1));

      expect(detector.state, DetectionState.monitoring);
    });

    test('a sustained fall is recognised', () {
      final AccidentDetector detector = AccidentDetector()..start();

      feed(detector, readings(enough, magnitudeG: 0.2));

      expect(detector.state, DetectionState.freeFall);
    });

    test('a fall followed by an impact is flagged', () {
      final AccidentDetector detector = AccidentDetector()..start();

      feed(detector, readings(enough, magnitudeG: 0.2));

      final DetectedImpact impact = detector.acceptImpactSample(
        sampleImpactAt(start.add(step * enough), magnitudeG: 9),
      )!;

      expect(impact.freeFallDetected, isTrue);
    });

    test('an impact with no fall before it is not flagged', () {
      final AccidentDetector detector = AccidentDetector()..start();

      final DetectedImpact impact = detector.acceptImpactSample(
        sampleImpactAt(start, magnitudeG: 9),
      )!;

      expect(impact.freeFallDetected, isFalse);
    });

    test('a fall too old to explain the impact is not attached', () {
      final AccidentDetector detector = AccidentDetector()..start();

      // The fall ends at the last of these readings.
      feed(detector, readings(enough, magnitudeG: 0.2));

      final DateTime fallEndedAt = start.add(step * (enough - 1));
      final DateTime impactAt = fallEndedAt
          .add(AppConfig.freeFallLatchWindow)
          .add(step);

      final DetectedImpact impact = detector.acceptImpactSample(
        sampleImpactAt(impactAt, magnitudeG: 9),
      )!;

      expect(impact.freeFallDetected, isFalse);
    });

    test('one fall explains only one impact', () {
      final AccidentDetector detector = AccidentDetector()..start();

      feed(detector, readings(enough, magnitudeG: 0.2));

      final DateTime firstImpactAt = start.add(step * enough);
      final DetectedImpact first = detector.acceptImpactSample(
        sampleImpactAt(firstImpactAt, magnitudeG: 9),
      )!;

      final DetectedImpact second = detector.acceptImpactSample(
        sampleImpactAt(
          firstImpactAt.add(AppConfig.impactCooldown),
          magnitudeG: 9,
        ),
      )!;

      expect(first.freeFallDetected, isTrue);
      expect(
        second.freeFallDetected,
        isFalse,
        reason: 'the latch is consumed, so a later impact cannot inherit it',
      );
    });

    test('a reading back above the threshold breaks the fall', () {
      final AccidentDetector detector = AccidentDetector()..start();

      // Just under the minimum, then a normal reading, then just under again:
      // the run is broken and never reaches the minimum.
      feed(detector, readings(enough - 1, magnitudeG: 0.2));
      feed(
        detector,
        readings(1, magnitudeG: 1, from: start.add(step * (enough - 1))),
      );
      feed(
        detector,
        readings(enough - 1, magnitudeG: 0.2, from: start.add(step * enough)),
      );

      expect(detector.state, DetectionState.monitoring);
    });
  });

  group('cooldown', () {
    test('a second impact inside the cooldown is ignored', () {
      final AccidentDetector detector = AccidentDetector()..start();

      detector.acceptImpactSample(sampleImpactAt(start, magnitudeG: 9));

      final DetectedImpact? second = detector.acceptImpactSample(
        sampleImpactAt(
          start.add(AppConfig.impactCooldown - step),
          magnitudeG: 9,
        ),
      );

      expect(second, isNull);
      expect(detector.impactCount, 1);
      expect(detector.state, DetectionState.cooldown);
    });

    test('an impact after the cooldown is accepted', () {
      final AccidentDetector detector = AccidentDetector()..start();

      detector.acceptImpactSample(sampleImpactAt(start, magnitudeG: 9));

      final DetectedImpact? second = detector.acceptImpactSample(
        sampleImpactAt(
          start.add(AppConfig.impactCooldown + step),
          magnitudeG: 9,
        ),
      );

      expect(second, isNotNull);
      expect(detector.impactCount, 2);
    });

    test('the state returns to monitoring once the cooldown passes', () {
      final AccidentDetector detector = AccidentDetector()..start();

      detector.acceptImpactSample(sampleImpactAt(start, magnitudeG: 9));
      expect(detector.state, DetectionState.cooldown);

      // A quiet reading, well after the cooldown, with no impact of its own.
      detector.acceptImpactSample(
        sampleImpactAt(
          start.add(AppConfig.impactCooldown + step),
          magnitudeG: 1,
        ),
      );

      expect(detector.state, DetectionState.monitoring);
    });

    test('start clears a cooldown left over from a previous session', () {
      final AccidentDetector detector = AccidentDetector()..start();
      detector.acceptImpactSample(sampleImpactAt(start, magnitudeG: 9));
      detector.stop();

      detector.start();

      expect(detector.state, DetectionState.monitoring);

      final DetectedImpact? impact = detector.acceptImpactSample(
        sampleImpactAt(start.add(step), magnitudeG: 9),
      );

      expect(impact, isNotNull, reason: 'the old cooldown must not carry over');
    });
  });

  group('timestamps', () {
    test('identical timestamps still accumulate free-fall time', () {
      // A platform whose timestamp resolution is coarser than its sampling
      // period reports the same instant repeatedly. Free-fall must still be
      // measurable, or the dropped-phone shape would never be recognised.
      final AccidentDetector detector = AccidentDetector()..start();

      final int enough =
          AppConfig.freeFallMinimumDuration.inMicroseconds ~/
          step.inMicroseconds;

      feed(detector, readings(enough, magnitudeG: 0.2, spacing: Duration.zero));

      expect(detector.state, DetectionState.freeFall);
    });

    test('a timestamp that steps backwards does not stall the detector', () {
      final AccidentDetector detector = AccidentDetector()..start();

      detector.acceptImpactSample(sampleImpactAt(start, magnitudeG: 1));
      detector.acceptImpactSample(
        sampleImpactAt(start.subtract(step), magnitudeG: 9),
      );

      expect(detector.impactCount, 1);
    });
  });

  group('state', () {
    test('start and stop are reflected, and counts survive', () {
      final AccidentDetector detector = AccidentDetector();

      expect(detector.state, DetectionState.stopped);

      detector.start();
      expect(detector.state, DetectionState.monitoring);

      detector.acceptImpactSample(sampleImpactAt(start, magnitudeG: 9));
      detector.stop();

      expect(detector.state, DetectionState.stopped);
      expect(
        detector.impactCount,
        1,
        reason: 'stopping must not erase what was already found',
      );
    });
  });
}
