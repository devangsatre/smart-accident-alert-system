import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/location_status.dart';

void main() {
  group('isPermissionProblem', () {
    test('is true for denied and deniedForever', () {
      expect(LocationStatus.denied.isPermissionProblem, isTrue);
      expect(LocationStatus.deniedForever.isPermissionProblem, isTrue);
    });

    test('is false for granted, a disabled service or no fix', () {
      expect(LocationStatus.granted.isPermissionProblem, isFalse);
      expect(LocationStatus.serviceDisabled.isPermissionProblem, isFalse);
      expect(LocationStatus.unavailable.isPermissionProblem, isFalse);
    });
  });

  group('isBlocked', () {
    test('is false only when a fix can be taken', () {
      expect(LocationStatus.granted.isBlocked, isFalse);
    });

    test('is true for every other status', () {
      expect(LocationStatus.denied.isBlocked, isTrue);
      expect(LocationStatus.deniedForever.isBlocked, isTrue);
      expect(LocationStatus.serviceDisabled.isBlocked, isTrue);
      expect(LocationStatus.unavailable.isBlocked, isTrue);
    });

    test('every status is either granted or blocked, never both', () {
      for (final LocationStatus status in LocationStatus.values) {
        expect(
          status.isBlocked,
          status != LocationStatus.granted,
          reason: 'unexpected isBlocked for $status',
        );
      }
    });
  });
}
