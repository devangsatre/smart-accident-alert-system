import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/accident_status.dart';

void main() {
  group('wireName', () {
    test('spells the backend\'s enum constants exactly', () {
      // `Accident.AccidentStatus` is `@Enumerated(EnumType.STRING)`, so these
      // strings are the contract. A wrong one silently fails to match.
      expect(AccidentStatus.detected.wireName, 'DETECTED');
      expect(AccidentStatus.confirming.wireName, 'CONFIRMING');
      expect(AccidentStatus.confirmed.wireName, 'CONFIRMED');
      expect(AccidentStatus.driverOk.wireName, 'DRIVER_OK');
      expect(AccidentStatus.cancelled.wireName, 'CANCELLED');
      expect(AccidentStatus.alertSent.wireName, 'ALERT_SENT');
    });
  });

  group('fromWireName', () {
    test('reads every constant the backend can send', () {
      for (final AccidentStatus status in AccidentStatus.values) {
        expect(AccidentStatus.fromWireName(status.wireName), status);
      }
    });

    test('is case- and whitespace-tolerant', () {
      expect(
        AccidentStatus.fromWireName(' alert_sent '),
        AccidentStatus.alertSent,
      );
    });

    test('returns null for a word this app does not know', () {
      // Not a default: guessing a status is guessing whether an ambulance was
      // called, so the caller has to handle not knowing.
      expect(AccidentStatus.fromWireName('TELEPORTED'), isNull);
    });

    test('returns null for a non-string', () {
      expect(AccidentStatus.fromWireName(null), isNull);
      expect(AccidentStatus.fromWireName(42), isNull);
    });
  });

  group('meaning', () {
    test('only ALERT_SENT means the alert has gone out', () {
      expect(AccidentStatus.alertSent.hasDispatchedAlert, isTrue);
      expect(AccidentStatus.confirmed.hasDispatchedAlert, isFalse);
      expect(AccidentStatus.confirming.hasDispatchedAlert, isFalse);
    });

    test('only CONFIRMING still owes the backend an answer', () {
      expect(AccidentStatus.confirming.awaitsDriverResponse, isTrue);
      expect(AccidentStatus.detected.awaitsDriverResponse, isFalse);
      expect(AccidentStatus.alertSent.awaitsDriverResponse, isFalse);
    });

    test('resolved statuses are the three terminal ones', () {
      expect(AccidentStatus.driverOk.isResolved, isTrue);
      expect(AccidentStatus.cancelled.isResolved, isTrue);
      expect(AccidentStatus.alertSent.isResolved, isTrue);

      expect(AccidentStatus.detected.isResolved, isFalse);
      expect(AccidentStatus.confirming.isResolved, isFalse);
      expect(AccidentStatus.confirmed.isResolved, isFalse);
    });

    test('every status has a label and an explanation', () {
      for (final AccidentStatus status in AccidentStatus.values) {
        expect(status.label, isNotEmpty);
        expect(status.explanation, isNotEmpty);
      }
    });
  });
}
