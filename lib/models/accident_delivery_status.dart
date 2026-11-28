import 'alert_delivery.dart';
import 'alert_delivery_outcome.dart';

/// Everything the backend knows about what was actually delivered for one
/// accident.
///
/// A mirror of `com.accident.alert.dto.AccidentDeliveryStatusResponse`, read by
/// `GET /api/accident/{id}/deliveries`. This is the answer to the question the
/// report response cannot answer (ANALYSIS.md F1): after a crash, *who has been
/// told, and did it work?* The accident row only carries a single `alertSent`
/// boolean, which cannot distinguish "every contact got the SMS" from "the
/// ambulance call was placed but Twilio refused every number"; the per-channel
/// [deliveries] make that distinction visible.
class AccidentDeliveryStatus {
  const AccidentDeliveryStatus({
    required this.accidentId,
    required this.deliveries,
    this.accidentStatus,
    this.alertSent,
    this.alertSentAt,
    this.sentCount = 0,
    this.failedCount = 0,
    this.skippedCount = 0,
  });

  /// Builds the status from the `data` object of a deliveries response.
  ///
  /// Returns null when the object cannot be understood - no accident id. That
  /// is a refusal rather than a default, for the same reason
  /// `RecordedAccident.fromJson` returns null: an id is what ties every claim
  /// on this screen to a real accident.
  ///
  /// Individual unreadable [deliveries] rows are dropped, so one odd record
  /// cannot hide the rest. A status that carried no `deliveries` key at all is
  /// read as "nothing attempted yet", which is what the backend means by an
  /// empty list.
  static AccidentDeliveryStatus? fromJson(Map<String, dynamic> json) {
    final int? accidentId = _asInt(json['accidentId']);

    if (accidentId == null) {
      return null;
    }

    final List<AlertDelivery> deliveries = _parseDeliveries(json['deliveries']);

    return AccidentDeliveryStatus(
      accidentId: accidentId,
      deliveries: deliveries,
      accidentStatus: _asText(json['accidentStatus']),
      alertSent: _asBool(json['alertSent']),
      alertSentAt: _asDateTime(json['alertSentAt']),
      sentCount:
          _asInt(json['sentCount']) ??
          _count(deliveries, AlertDeliveryOutcome.sent),
      failedCount:
          _asInt(json['failedCount']) ??
          _count(deliveries, AlertDeliveryOutcome.failed),
      skippedCount:
          _asInt(json['skippedCount']) ??
          _count(deliveries, AlertDeliveryOutcome.skipped),
    );
  }

  /// The accident these attempts belong to.
  final int accidentId;

  /// The accident's status as the backend spells it, or null when unreadable.
  ///
  /// Untyped on purpose: this endpoint's job is to report deliveries, and a
  /// status word this app does not know should not prevent the delivery lines
  /// from being shown.
  final String? accidentStatus;

  /// Whether the accident row itself records the full alert as dispatched.
  ///
  /// Kept beside the per-channel rows rather than instead of them, because the
  /// two can legitimately disagree for a moment: `alertSent` is set after the
  /// dispatch returns, while the last delivery row may still be being written
  /// by the asynchronous email thread.
  final bool? alertSent;

  /// When the backend recorded the alert as dispatched, if it has.
  final DateTime? alertSentAt;

  /// One entry per (channel, recipient) attempt, oldest first.
  final List<AlertDelivery> deliveries;

  /// How many attempts the provider accepted.
  final int sentCount;

  /// How many attempts the provider refused or that threw.
  final int failedCount;

  /// How many channels were not attempted, for the recorded reason.
  final int skippedCount;

  /// Whether something was attempted at all.
  ///
  /// False means the accident was recorded but nothing has been dispatched yet -
  /// for example a LOW-severity accident still waiting on the driver. "Nothing
  /// sent yet" and "everything failed" are different, and the panel says so.
  bool get hasAttempts => deliveries.isNotEmpty;

  /// Whether any attempt was refused by a provider.
  bool get hasFailures => failedCount > 0;

  /// Whether at least one attempt was accepted.
  bool get hasAnySuccess => sentCount > 0;

  static List<AlertDelivery> _parseDeliveries(Object? value) {
    if (value is! List) {
      return const <AlertDelivery>[];
    }

    return value
        .whereType<Map<String, dynamic>>()
        .map(AlertDelivery.fromJson)
        .whereType<AlertDelivery>()
        .toList(growable: false);
  }

  static int _count(
    List<AlertDelivery> deliveries,
    AlertDeliveryOutcome outcome,
  ) {
    return deliveries.where((AlertDelivery d) => d.outcome == outcome).length;
  }

  static int? _asInt(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value.trim());
    }
    return null;
  }

  static bool? _asBool(Object? value) {
    return value is bool ? value : null;
  }

  static DateTime? _asDateTime(Object? value) {
    if (value is! String) {
      return null;
    }
    return DateTime.tryParse(value.trim());
  }

  static String? _asText(Object? value) {
    if (value is! String) {
      return null;
    }
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
