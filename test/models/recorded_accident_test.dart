import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/accident_severity.dart';
import 'package:accident_alert_app/models/accident_status.dart';
import 'package:accident_alert_app/models/recorded_accident.dart';

import '../helpers/accident_test_data.dart';

void main() {
  group('fromJson', () {
    test('reads the fields the app acts on', () {
      final RecordedAccident? accident = RecordedAccident.fromJson(
        accidentJson(
          id: 7,
          severity: 'HIGH',
          status: 'ALERT_SENT',
          impactMagnitude: 18.6,
          alertSent: true,
          maxConfirmationAttempts: 1,
        ),
      );

      expect(accident, isNotNull);
      expect(accident!.id, 7);
      expect(accident.status, AccidentStatus.alertSent);
      expect(accident.severity, AccidentSeverity.high);
      expect(accident.impactMagnitudeG, 18.6);
      expect(accident.alertSent, isTrue);
      expect(accident.maxConfirmationAttempts, 1);
    });

    test('parses the nested driver id when it is present', () {
      final RecordedAccident accident = RecordedAccident.fromJson(
        accidentJson(driverId: 12),
      )!;

      expect(accident.driverId, 12);
    });

    test('does not require the lazy driver association', () {
      // A row without the association is exactly the F1 shape that makes the
      // real endpoint answer 500 - but when a body does arrive, the record must
      // still parse.
      final RecordedAccident? accident = RecordedAccident.fromJson(
        accidentJson(includeDriver: false),
      );

      expect(accident, isNotNull);
      expect(accident!.driverId, isNull);
    });

    test('says so rather than guessing when there is no id', () {
      final Map<String, dynamic> json = accidentJson()..remove('id');

      expect(RecordedAccident.fromJson(json), isNull);
    });

    test('says so rather than guessing when the status is unknown', () {
      final Map<String, dynamic> json = accidentJson(status: 'MYSTERY');

      expect(RecordedAccident.fromJson(json), isNull);
    });

    test('a missing severity is null, not a guess', () {
      final Map<String, dynamic> json = accidentJson()..remove('severity');

      final RecordedAccident accident = RecordedAccident.fromJson(json)!;

      expect(accident.severity, isNull);
    });

    test('reads a status case-insensitively', () {
      final RecordedAccident accident = RecordedAccident.fromJson(
        accidentJson(status: 'driver_ok'),
      )!;

      expect(accident.status, AccidentStatus.driverOk);
    });
  });

  group('meaning', () {
    test('hasDispatchedAlert follows the status or the stored flag', () {
      final RecordedAccident byStatus = RecordedAccident.fromJson(
        accidentJson(status: 'ALERT_SENT'),
      )!;
      final RecordedAccident byFlag = RecordedAccident.fromJson(
        accidentJson(status: 'CONFIRMED', alertSent: true),
      )!;
      final RecordedAccident neither = RecordedAccident.fromJson(
        accidentJson(status: 'CONFIRMING'),
      )!;

      expect(byStatus.hasDispatchedAlert, isTrue);
      expect(byFlag.hasDispatchedAlert, isTrue);
      expect(neither.hasDispatchedAlert, isFalse);
    });

    test('awaitsDriverResponse is true only while CONFIRMING', () {
      expect(
        RecordedAccident.fromJson(accidentJson(status: 'CONFIRMING'))!
            .awaitsDriverResponse,
        isTrue,
      );
      expect(
        RecordedAccident.fromJson(accidentJson(status: 'ALERT_SENT'))!
            .awaitsDriverResponse,
        isFalse,
      );
    });

    test('formattedMagnitudeG carries the unit when magnitude is known', () {
      final RecordedAccident accident = RecordedAccident.fromJson(
        accidentJson(impactMagnitude: 9.5),
      )!;

      expect(accident.formattedMagnitudeG, '9.50 G');
    });

    test('formattedMagnitudeG is null when the backend did not state one', () {
      final Map<String, dynamic> json = accidentJson()
        ..remove('impactMagnitude');

      final RecordedAccident accident = RecordedAccident.fromJson(json)!;

      expect(accident.formattedMagnitudeG, isNull);
    });
  });
}
