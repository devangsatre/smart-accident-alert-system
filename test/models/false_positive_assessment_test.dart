import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/false_positive_assessment.dart';
import 'package:accident_alert_app/utils/app_config.dart';

void main() {
  group('a clean impact', () {
    test('scores nothing when no signal applies', () {
      final FalsePositiveAssessment assessment =
          FalsePositiveAssessment.evaluate(
            freeFallDetected: false,
            preImpactSpeedKmh: 60,
            postImpactSpeedKmh: 5,
          );

      expect(assessment.suspected, isFalse);
      expect(assessment.score, 0);
      expect(assessment.reasons, isEmpty);
      expect(assessment.hasSignals, isFalse);
    });

    test('says so rather than rendering an empty reason list', () {
      expect(FalsePositiveAssessment.clean.summary, 'No suspicious signals');
    });
  });

  group('free-fall', () {
    test('alone is enough to reach the suspicion threshold', () {
      // The dropped-phone shape is the most specific signal the product has,
      // and its weight is deliberately the threshold by itself.
      final FalsePositiveAssessment assessment =
          FalsePositiveAssessment.evaluate(freeFallDetected: true);

      expect(assessment.score, AppConfig.falsePositiveFreeFallWeight);
      expect(assessment.suspected, isTrue);
      expect(assessment.reasons, contains('free-fall detected before impact'));
    });

    test('is not manufactured from an absent speed reading', () {
      // A null speed means the GPS check could not run, not that the vehicle
      // was stationary. Scoring it as suspicious would turn a hardware failure
      // into a false accusation about the crash.
      final FalsePositiveAssessment assessment =
          FalsePositiveAssessment.evaluate(
            freeFallDetected: false,
            preImpactSpeedKmh: null,
            postImpactSpeedKmh: null,
          );

      expect(assessment.score, 0);
      expect(assessment.suspected, isFalse);
    });
  });

  group('low pre-impact speed', () {
    test('scores when the vehicle was barely moving', () {
      final FalsePositiveAssessment assessment =
          FalsePositiveAssessment.evaluate(
            freeFallDetected: false,
            preImpactSpeedKmh: AppConfig.falsePositiveMinRealCrashSpeedKmh - 1,
          );

      expect(assessment.score, AppConfig.falsePositiveLowSpeedWeight);
      expect(assessment.suspected, isFalse, reason: '30 is short of 50');
      expect(assessment.reasons.single, contains('low pre-impact speed'));
    });

    test('does not score at or above the real-crash speed', () {
      final FalsePositiveAssessment assessment =
          FalsePositiveAssessment.evaluate(
            freeFallDetected: false,
            preImpactSpeedKmh: AppConfig.falsePositiveMinRealCrashSpeedKmh,
          );

      expect(assessment.score, 0);
    });

    test('ignores a negative speed, which is a broken reading', () {
      final FalsePositiveAssessment assessment =
          FalsePositiveAssessment.evaluate(
            freeFallDetected: false,
            preImpactSpeedKmh: -4,
          );

      expect(assessment.score, 0);
    });
  });

  group('no speed drop after impact', () {
    test('scores when a fast vehicle did not slow down', () {
      final FalsePositiveAssessment assessment =
          FalsePositiveAssessment.evaluate(
            freeFallDetected: false,
            preImpactSpeedKmh: AppConfig.falsePositiveSpeedDropAppliesAboveKmh,
            postImpactSpeedKmh:
                AppConfig.falsePositiveSpeedDropAppliesAboveKmh - 1,
          );

      expect(assessment.score, AppConfig.falsePositiveNoSpeedDropWeight);
      expect(
        assessment.reasons.single,
        contains('without significant speed reduction'),
      );
    });

    test('does not score when the vehicle did slow down', () {
      final FalsePositiveAssessment assessment =
          FalsePositiveAssessment.evaluate(
            freeFallDetected: false,
            preImpactSpeedKmh: 60,
            postImpactSpeedKmh: 20,
          );

      expect(assessment.score, 0);
    });

    test('does not apply below the speed the check is meant for', () {
      // A slow bump cannot be judged on speed drop, so the signal is skipped
      // rather than fired - the backend hard-codes the same 20 km/h bar.
      final FalsePositiveAssessment assessment =
          FalsePositiveAssessment.evaluate(
            freeFallDetected: false,
            preImpactSpeedKmh:
                AppConfig.falsePositiveSpeedDropAppliesAboveKmh - 1,
            postImpactSpeedKmh: 0,
          );

      expect(assessment.score, 0);
    });

    test('cannot fire without a post-impact speed', () {
      final FalsePositiveAssessment assessment =
          FalsePositiveAssessment.evaluate(
            freeFallDetected: false,
            preImpactSpeedKmh: 60,
            postImpactSpeedKmh: null,
          );

      expect(assessment.score, 0);
    });
  });

  group('combined signals', () {
    test('a fall plus a low speed reaches the threshold', () {
      final FalsePositiveAssessment assessment =
          FalsePositiveAssessment.evaluate(
            freeFallDetected: true,
            preImpactSpeedKmh: 0,
          );

      expect(
        assessment.score,
        AppConfig.falsePositiveFreeFallWeight +
            AppConfig.falsePositiveLowSpeedWeight,
      );
      expect(assessment.suspected, isTrue);
      expect(assessment.reasons.length, 2);
    });

    test('a sustained speed scores the no-drop signal', () {
      final FalsePositiveAssessment assessment =
          FalsePositiveAssessment.evaluate(
            freeFallDetected: false,
            preImpactSpeedKmh: 25,
            postImpactSpeedKmh: 25,
          );

      expect(assessment.score, AppConfig.falsePositiveNoSpeedDropWeight);
    });

    test('summarises every reason it found', () {
      final FalsePositiveAssessment assessment =
          FalsePositiveAssessment.evaluate(
            freeFallDetected: true,
            preImpactSpeedKmh: 3,
          );

      expect(assessment.summary, contains('free-fall'));
      expect(assessment.summary, contains('low pre-impact speed'));
      expect(assessment.hasSignals, isTrue);
    });
  });

  group('consequence', () {
    test(
      'a suspicion shortens the confirmation but never cancels the alert',
      () {
        final FalsePositiveAssessment suspected =
            FalsePositiveAssessment.evaluate(freeFallDetected: true);

        expect(suspected.suspected, isTrue);
        expect(suspected.consequence, contains('alert is still raised'));
        expect(suspected.consequence, contains('once instead of'));
      },
    );

    test('a clean verdict says the normal confirmation applies', () {
      expect(
        FalsePositiveAssessment.clean.consequence,
        contains('normal confirmation applies'),
      );
    });
  });
}
