import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/accident_delivery_status.dart';
import 'package:accident_alert_app/models/alert_channel.dart';
import 'package:accident_alert_app/models/alert_delivery_outcome.dart';

import '../helpers/accident_test_data.dart';

/// The parse of the delivery status the panel renders.
///
/// The properties asserted here are the ones the panel depends on to avoid
/// lying: an unreadable status is refused, unreadable rows are dropped rather
/// than taking the rest with them, and the three outcome counts stay separate.
void main() {
  group('AlertChannel', () {
    test('round-trips every wire name the backend writes', () {
      for (final AlertChannel channel in AlertChannel.values) {
        expect(AlertChannel.fromWireName(channel.wireName), channel);
      }
    });

    test('returns null for a channel this app does not know', () {
      expect(AlertChannel.fromWireName('CARRIER_PIGEON'), isNull);
      expect(AlertChannel.fromWireName(null), isNull);
      expect(AlertChannel.fromWireName(42), isNull);
    });

    test('maps the ambulance channel to its wire name', () {
      expect(AlertChannel.ambulanceCall.wireName, 'AMBULANCE_CALL');
    });
  });

  group('AlertDeliveryOutcome', () {
    test('round-trips every wire name', () {
      for (final AlertDeliveryOutcome outcome in AlertDeliveryOutcome.values) {
        expect(AlertDeliveryOutcome.fromWireName(outcome.wireName), outcome);
      }
    });

    test('returns null for an outcome this app does not know', () {
      expect(AlertDeliveryOutcome.fromWireName('QUEUED_MAYBE'), isNull);
    });
  });

  group('AccidentDeliveryStatus.fromJson', () {
    test('reads the accident id, status and every delivery', () {
      final Map<String, dynamic> json =
          (decodeEnvelope(accidentDeliveryStatusBody())['data'] as Map)
              .cast<String, dynamic>();

      final AccidentDeliveryStatus? status = AccidentDeliveryStatus.fromJson(
        json,
      );

      expect(status, isNotNull);
      expect(status!.accidentId, 42);
      expect(status.accidentStatus, 'ALERT_SENT');
      expect(status.alertSent, isTrue);
      expect(status.deliveries, hasLength(3));
      expect(status.sentCount, 2);
      expect(status.failedCount, 1);
      expect(status.skippedCount, 0);
      expect(status.hasAttempts, isTrue);
      expect(status.hasFailures, isTrue);
      expect(status.hasAnySuccess, isTrue);
    });

    test('keeps the ambulance call distinct from a contact call', () {
      final Map<String, dynamic> json =
          (decodeEnvelope(accidentDeliveryStatusBody())['data'] as Map)
              .cast<String, dynamic>();

      final AccidentDeliveryStatus status = AccidentDeliveryStatus.fromJson(
        json,
      )!;

      expect(
        status.deliveries.map((d) => d.channel),
        contains(AlertChannel.ambulanceCall),
      );
    });

    test('an empty delivery list is a real answer, not a failure', () {
      final Map<String, dynamic> json =
          (decodeEnvelope(
                    accidentDeliveryStatusBody(
                      deliveries: <Map<String, dynamic>>[],
                      alertSent: false,
                      accidentStatus: 'CONFIRMING',
                    ),
                  )['data']
                  as Map)
              .cast<String, dynamic>();

      final AccidentDeliveryStatus status = AccidentDeliveryStatus.fromJson(
        json,
      )!;

      expect(status.hasAttempts, isFalse);
      expect(status.hasFailures, isFalse);
      expect(status.deliveries, isEmpty);
      expect(status.accidentStatus, 'CONFIRMING');
    });

    test('refuses a payload with no accident id', () {
      expect(AccidentDeliveryStatus.fromJson(<String, dynamic>{}), isNull);
    });

    test('drops an unreadable row but keeps the readable ones', () {
      final Map<String, dynamic> json =
          (decodeEnvelope(
                    accidentDeliveryStatusBody(
                      deliveries: <Map<String, dynamic>>[
                        alertDeliveryJson(id: 1),
                        <String, dynamic>{
                          'id': 2,
                          'channel': 'CARRIER_PIGEON',
                          'recipient': 'x',
                          'outcome': 'SENT',
                        },
                      ],
                    ),
                  )['data']
                  as Map)
              .cast<String, dynamic>();

      final AccidentDeliveryStatus status = AccidentDeliveryStatus.fromJson(
        json,
      )!;

      expect(status.deliveries, hasLength(1));
      expect(status.deliveries.single.id, 1);
    });

    test('recomputes the counts when the backend omitted them', () {
      final AccidentDeliveryStatus status = AccidentDeliveryStatus.fromJson(
        <String, dynamic>{
          'accidentId': 5,
          'deliveries': <Map<String, dynamic>>[
            alertDeliveryJson(id: 1, outcome: 'SENT'),
            alertDeliveryJson(id: 2, outcome: 'SKIPPED'),
          ],
        },
      )!;

      expect(status.sentCount, 1);
      expect(status.skippedCount, 1);
      expect(status.failedCount, 0);
    });
  });
}
