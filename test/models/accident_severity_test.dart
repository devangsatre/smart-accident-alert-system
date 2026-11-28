import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/accident_severity.dart';
import 'package:accident_alert_app/utils/app_config.dart';

void main() {
  group('classify', () {
    test('is LOW just below the medium threshold', () {
      expect(
        AccidentSeverity.classify(AppConfig.mediumImpactThresholdG - 0.01),
        AccidentSeverity.low,
      );
    });

    test('is MEDIUM exactly on the medium threshold', () {
      // The backend's comparison is `>=`, so the boundary belongs to the higher
      // band. A `<` here would disagree with `calculateSeverity` about a crash
      // sitting exactly on the line.
      expect(
        AccidentSeverity.classify(AppConfig.mediumImpactThresholdG),
        AccidentSeverity.medium,
      );
    });

    test('is MEDIUM just below the high threshold', () {
      expect(
        AccidentSeverity.classify(AppConfig.highImpactThresholdG - 0.01),
        AccidentSeverity.medium,
      );
    });

    test('is HIGH exactly on the high threshold', () {
      expect(
        AccidentSeverity.classify(AppConfig.highImpactThresholdG),
        AccidentSeverity.high,
      );
    });

    test('is HIGH well above the high threshold', () {
      expect(AccidentSeverity.classify(40), AccidentSeverity.high);
    });

    test('is LOW for an ordinary resting reading', () {
      // A phone sitting still reads about 1G. Classifying that as an impact
      // would make every stationary phone look like a crash.
      expect(AccidentSeverity.classify(1), AccidentSeverity.low);
    });
  });

  group('wireName', () {
    test('matches the names the backend enum accepts', () {
      expect(AccidentSeverity.low.wireName, 'LOW');
      expect(AccidentSeverity.medium.wireName, 'MEDIUM');
      expect(AccidentSeverity.high.wireName, 'HIGH');
    });
  });

  group('requiresImmediateAlert', () {
    test('is true only for HIGH', () {
      expect(AccidentSeverity.high.requiresImmediateAlert, isTrue);
      expect(AccidentSeverity.medium.requiresImmediateAlert, isFalse);
      expect(AccidentSeverity.low.requiresImmediateAlert, isFalse);
    });
  });

  group('labels', () {
    test('are spelled out for the badge', () {
      expect(AccidentSeverity.low.label, 'Low');
      expect(AccidentSeverity.medium.label, 'Medium');
      expect(AccidentSeverity.high.label, 'High');
    });

    test('every band has a non-empty explanation', () {
      for (final AccidentSeverity severity in AccidentSeverity.values) {
        expect(severity.explanation, isNotEmpty);
      }
    });
  });
}
