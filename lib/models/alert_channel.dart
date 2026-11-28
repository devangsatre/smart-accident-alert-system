/// One transport the backend can send an emergency alert on.
///
/// A mirror of `com.accident.alert.entity.AlertChannel`, whose names are the
/// wire contract: `AlertDelivery.channel` is `@Enumerated(EnumType.STRING)` and
/// `AlertDeliveryResponse` sends `AlertChannel.wireName()`, so a rename on
/// either side breaks the other. The values here are therefore spelled out
/// rather than derived, and [fromWireName] returns null for a word this app does
/// not know instead of guessing.
///
/// The set is deliberately the *transports*, not the messages: an accident sends
/// an informational SMS when the driver says they are OK and an emergency SMS
/// otherwise, but both are [sms]. What varies is recorded on the delivery row's
/// outcome, not on the channel.
enum AlertChannel {
  /// Twilio SMS to an emergency contact.
  sms,

  /// Twilio WhatsApp message to an emergency contact.
  whatsapp,

  /// HTML email to an emergency contact, sent asynchronously.
  email,

  /// Twilio voice call placed to the configured ambulance number.
  ambulanceCall,

  /// Twilio voice call placed to an emergency contact (HIGH severity only).
  contactCall;

  /// The name the backend writes on the wire.
  String get wireName => switch (this) {
    AlertChannel.sms => 'SMS',
    AlertChannel.whatsapp => 'WHATSAPP',
    AlertChannel.email => 'EMAIL',
    AlertChannel.ambulanceCall => 'AMBULANCE_CALL',
    AlertChannel.contactCall => 'CONTACT_CALL',
  };

  /// Reads a channel the backend sent, or null when the word is not one this
  /// app knows.
  ///
  /// Null rather than a default: a channel the app cannot name is not a reason
  /// to show the driver a transport that was never used.
  static AlertChannel? fromWireName(Object? value) {
    if (value is! String) {
      return null;
    }

    final String trimmed = value.trim().toUpperCase();

    for (final AlertChannel channel in AlertChannel.values) {
      if (channel.wireName == trimmed) {
        return channel;
      }
    }

    return null;
  }

  /// Short label for the status screen.
  String get label => switch (this) {
    AlertChannel.sms => 'SMS',
    AlertChannel.whatsapp => 'WhatsApp',
    AlertChannel.email => 'Email',
    AlertChannel.ambulanceCall => 'Ambulance call',
    AlertChannel.contactCall => 'Contact call',
  };

  /// The glyph this channel is shown with.
  ///
  /// Kept beside the label so a screen never has to build its own switch over
  /// the channel and risk disagreeing with the one used for wording.
  String get glyph => switch (this) {
    AlertChannel.sms => '💬',
    AlertChannel.whatsapp => '🟢',
    AlertChannel.email => '📧',
    AlertChannel.ambulanceCall => '🚑',
    AlertChannel.contactCall => '📞',
  };
}
