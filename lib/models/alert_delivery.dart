import 'alert_channel.dart';
import 'alert_delivery_outcome.dart';

/// One recorded attempt to deliver one alert, on one channel, to one recipient.
///
/// A mirror of `com.accident.alert.dto.AlertDeliveryResponse`, which is itself a
/// projection of one `alert_deliveries` row. The status screen shows one line per
/// record, so this is the smallest unit of "who was told, and did it work?".
///
/// Only the fields the app can act on are parsed, and an unreadable [channel] or
/// [outcome] makes [fromJson] return null rather than guessing - a status line
/// that invented what a provider did would be worse than no line at all. The
/// service drops such rows, so one odd record cannot hide the rest.
class AlertDelivery {
  const AlertDelivery({
    required this.channel,
    required this.outcome,
    required this.recipient,
    this.id,
    this.detail,
    this.attemptedAt,
  });

  /// Builds a record from one element of the status response's `deliveries`
  /// list, or null when it cannot be understood.
  static AlertDelivery? fromJson(Map<String, dynamic> json) {
    final AlertChannel? channel = AlertChannel.fromWireName(json['channel']);
    final AlertDeliveryOutcome? outcome = AlertDeliveryOutcome.fromWireName(
      json['outcome'],
    );
    final String? recipient = _asText(json['recipient']);

    if (channel == null || outcome == null || recipient == null) {
      return null;
    }

    return AlertDelivery(
      id: _asInt(json['id']),
      channel: channel,
      outcome: outcome,
      recipient: recipient,
      detail: _asText(json['detail']),
      attemptedAt: _asDateTime(json['attemptedAt']),
    );
  }

  /// Row id, when the backend supplied one.
  ///
  /// Used as a stable key in lists; not shown to the driver.
  final int? id;

  /// Which transport was used.
  final AlertChannel channel;

  /// What happened.
  final AlertDeliveryOutcome outcome;

  /// The phone number or email address that was addressed, as the backend
  /// dialled it.
  ///
  /// This is the delivery's own knowledge - the backend stores the address, not
  /// who owns it - so the panel shows exactly this rather than looking up a
  /// contact name that may no longer match.
  final String recipient;

  /// The provider's reason when it failed, or why nothing was attempted.
  final String? detail;

  /// When the attempt finished, when the backend said.
  final DateTime? attemptedAt;

  /// Whether the provider accepted this attempt.
  bool get wasSent => outcome == AlertDeliveryOutcome.sent;

  /// Whether the provider refused this attempt.
  bool get didFail => outcome == AlertDeliveryOutcome.failed;

  /// Whether nothing was attempted, for [detail]'s reason.
  bool get wasSkipped => outcome == AlertDeliveryOutcome.skipped;

  static int? _asInt(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return null;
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
