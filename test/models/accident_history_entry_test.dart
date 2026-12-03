import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/accident_history_entry.dart';
import 'package:accident_alert_app/models/accident_severity.dart';
import 'package:accident_alert_app/models/accident_status.dart';

import '../helpers/accident_test_data.dart';

/// `AccidentHistoryEntry` is the read-side counterpart of `RecordedAccident`,
/// and the difference is the whole point: a history row is lenient about every
/// field except its id, because one unreadable row must not blank the list.
void main() {
  group('fromJson', () {
    test('reads a full row exactly as the backend sent it', () {
      final AccidentHistoryEntry? entry = AccidentHistoryEntry.fromJson(
        accidentHistoryRowJson(
          id: 42,
          severity: 'HIGH',
          status: 'ALERT_SENT',
          impactMagnitude: 18.6,
          alertSent: true,
          alertSentAt: '2026-09-19T17:00:06',
          resolvedAt: '2026-09-19T17:02:00',
          notes: 'Ambulance dispatched.',
        ),
      );

      expect(entry, isNotNull);
      expect(entry!.id, 42);
      expect(entry.driverId, 7);
      expect(entry.severity, AccidentSeverity.high);
      expect(entry.status, AccidentStatus.alertSent);
      expect(entry.impactMagnitudeG, 18.6);
      expect(entry.alertSent, isTrue);
      expect(entry.detectedAt, DateTime(2026, 9, 19, 17, 0, 0));
      expect(entry.resolvedAt, DateTime(2026, 9, 19, 17, 2, 0));
      expect(entry.alertSentAt, DateTime(2026, 9, 19, 17, 0, 6));
      expect(entry.latitude, 19.8762);
      expect(entry.longitude, 75.3433);
      expect(entry.locationAddress, 'Jalna Road, Aurangabad');
      expect(entry.notes, 'Ambulance dispatched.');
    });

    test('a row with no id is refused, because it cannot be told apart', () {
      final Map<String, dynamic> json = accidentHistoryRowJson();
      json.remove('id');

      expect(AccidentHistoryEntry.fromJson(json), isNull);
    });

    test('a null id is refused too', () {
      expect(
        AccidentHistoryEntry.fromJson(accidentHistoryRowJson()..['id'] = null),
        isNull,
      );
    });

    test('an unknown severity word becomes null rather than a guess', () {
      final AccidentHistoryEntry? entry = AccidentHistoryEntry.fromJson(
        accidentHistoryRowJson(severity: 'CATASTROPHIC'),
      );

      expect(entry, isNotNull);
      expect(entry!.severity, isNull);
      expect(entry.id, 42, reason: 'the row is still usable');
    });

    test('an unknown status word becomes null rather than a guess', () {
      final AccidentHistoryEntry? entry = AccidentHistoryEntry.fromJson(
        accidentHistoryRowJson(status: 'TELEPORTED'),
      );

      expect(entry, isNotNull);
      expect(entry!.status, isNull);
    });

    test('a lowercase severity from a future backend still parses', () {
      final AccidentHistoryEntry? entry = AccidentHistoryEntry.fromJson(
        accidentHistoryRowJson(severity: 'medium', status: 'driver_ok'),
      );

      expect(entry!.severity, AccidentSeverity.medium);
      expect(entry.status, AccidentStatus.driverOk);
    });

    test('missing optional fields are null, never zero or now', () {
      final Map<String, dynamic> json = accidentHistoryRowJson();
      for (final String key in <String>[
        'severity',
        'status',
        'impactMagnitude',
        'detectedAt',
        'latitude',
        'longitude',
        'locationAddress',
        'confirmationAttempts',
        'maxConfirmationAttempts',
      ]) {
        json[key] = null;
      }

      final AccidentHistoryEntry entry = AccidentHistoryEntry.fromJson(json)!;

      expect(entry.severity, isNull);
      expect(entry.status, isNull);
      expect(entry.impactMagnitudeG, isNull);
      expect(entry.detectedAt, isNull);
      expect(entry.hasCoordinates, isFalse);
      expect(entry.locationAddress, isNull);
      expect(entry.confirmationAttempts, isNull);
      expect(entry.formattedMagnitudeG, isNull);
      expect(entry.formattedCoordinates, isNull);
    });

    test('a malformed timestamp is null, not an exception', () {
      final AccidentHistoryEntry entry = AccidentHistoryEntry.fromJson(
        accidentHistoryRowJson(detectedAt: 'not a date'),
      )!;

      expect(entry.detectedAt, isNull);
    });

    test('blank text is treated as absent', () {
      final AccidentHistoryEntry entry = AccidentHistoryEntry.fromJson(
        accidentHistoryRowJson(locationAddress: '   ', notes: ''),
      )!;

      expect(entry.locationAddress, isNull);
      expect(entry.notes, isNull);
    });

    test('numbers sent as strings are still read', () {
      final Map<String, dynamic> json = accidentHistoryRowJson();
      json['impactMagnitude'] = '12.5';
      json['latitude'] = '19.8762';
      json['longitude'] = '75.3433';

      final AccidentHistoryEntry entry = AccidentHistoryEntry.fromJson(json)!;

      expect(entry.impactMagnitudeG, 12.5);
      expect(entry.latitude, 19.8762);
      expect(entry.longitude, 75.3433);
    });

    test('an integer magnitude is widened to a double', () {
      final Map<String, dynamic> json = accidentHistoryRowJson();
      json['impactMagnitude'] = 12;

      expect(AccidentHistoryEntry.fromJson(json)!.impactMagnitudeG, 12.0);
    });

    test('boolean fields default to false when absent, not null', () {
      final Map<String, dynamic> json = accidentHistoryRowJson();
      json.remove('alertSent');
      json.remove('driverResponded');
      json.remove('falsePositiveSuspected');

      final AccidentHistoryEntry entry = AccidentHistoryEntry.fromJson(json)!;

      expect(entry.alertSent, isFalse);
      expect(entry.driverResponded, isFalse);
      expect(entry.falsePositiveSuspected, isFalse);
    });

    test('a string "true" is not read as a boolean', () {
      // Reading it as true would claim an alert was sent on no evidence.
      final Map<String, dynamic> json = accidentHistoryRowJson();
      json['alertSent'] = 'true';

      expect(AccidentHistoryEntry.fromJson(json)!.alertSent, isFalse);
    });

    test(
      'freeFallDetected stays nullable, because null means not reported',
      () {
        final Map<String, dynamic> json = accidentHistoryRowJson();
        json['freeFallDetected'] = null;

        expect(AccidentHistoryEntry.fromJson(json)!.freeFallDetected, isNull);
      },
    );
  });

  group('hasCoordinates', () {
    test('needs both halves', () {
      expect(
        AccidentHistoryEntry.fromJson(accidentHistoryRowJson())!.hasCoordinates,
        isTrue,
      );

      expect(
        AccidentHistoryEntry.fromJson(accidentHistoryRowJson(longitude: null))!
            .hasCoordinates,
        isFalse,
      );

      expect(
        AccidentHistoryEntry.fromJson(accidentHistoryRowJson(latitude: null))!
            .hasCoordinates,
        isFalse,
      );
    });
  });

  group('formattedMagnitudeG', () {
    test('two decimals with the unit', () {
      expect(
        AccidentHistoryEntry.fromJson(
          accidentHistoryRowJson(impactMagnitude: 9.456),
        )!.formattedMagnitudeG,
        '9.46 G',
      );
    });

    test('is null when nothing was recorded', () {
      expect(
        AccidentHistoryEntry.fromJson(
          accidentHistoryRowJson(impactMagnitude: null),
        )!.formattedMagnitudeG,
        isNull,
      );
    });
  });

  group('formattedCoordinates', () {
    test('six decimals, latitude first', () {
      expect(
        AccidentHistoryEntry.fromJson(accidentHistoryRowJson())!
            .formattedCoordinates,
        '19.876200, 75.343300',
      );
    });

    test('is null when either half is missing', () {
      expect(
        AccidentHistoryEntry.fromJson(accidentHistoryRowJson(latitude: null))!
            .formattedCoordinates,
        isNull,
      );
    });
  });
}
