/// What happened when the backend tried to deliver one alert on one channel.
///
/// A mirror of `com.accident.alert.entity.AlertDeliveryOutcome`. The three cases
/// have to stay distinguishable on the status screen, because they mean very
/// different things to someone who may be waiting for help:
///
/// * [sent] - the provider accepted it. Not proof it reached a handset, but
///   proof the backend did its part.
/// * [failed] - the provider refused it, or the attempt threw.
/// * [skipped] - nothing was attempted: the channel is disabled in
///   configuration, the contact has no address for it, or the same message had
///   already been sent to that recipient for this accident.
///
/// [skipped] is deliberately not shown as a failure. A skipped channel is not an
/// outage, and calling it one would send the driver looking for a problem that
/// does not exist.
enum AlertDeliveryOutcome {
  /// The provider accepted the message or call.
  sent,

  /// The provider refused it, or the attempt threw.
  failed,

  /// Nothing was attempted, for the reason on the delivery record.
  skipped;

  /// The name the backend writes on the wire.
  String get wireName => switch (this) {
    AlertDeliveryOutcome.sent => 'SENT',
    AlertDeliveryOutcome.failed => 'FAILED',
    AlertDeliveryOutcome.skipped => 'SKIPPED',
  };

  /// Reads an outcome the backend sent, or null when the word is not one this
  /// app knows.
  static AlertDeliveryOutcome? fromWireName(Object? value) {
    if (value is! String) {
      return null;
    }

    final String trimmed = value.trim().toUpperCase();

    for (final AlertDeliveryOutcome outcome in AlertDeliveryOutcome.values) {
      if (outcome.wireName == trimmed) {
        return outcome;
      }
    }

    return null;
  }

  /// Short label for the status screen.
  String get label => switch (this) {
    AlertDeliveryOutcome.sent => 'Sent',
    AlertDeliveryOutcome.failed => 'Failed',
    AlertDeliveryOutcome.skipped => 'Skipped',
  };
}
