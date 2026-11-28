/// How far the backend has taken one reported accident.
///
/// A direct mirror of `Accident.AccidentStatus` in the Spring backend, and the
/// app's only honest source of truth for what happened after a report. Nothing
/// here is inferred: the app never decides that an alert *was* sent, it reads
/// the status the backend answered with.
///
/// The distinction that matters for a life-safety client is between a status
/// that means "the alert has already gone out" and one that means "the backend
/// is still asking". `AccidentService` sets `ALERT_SENT` only after
/// `AlertService.sendFullEmergencyAlert` has run - SMS, email, WhatsApp and the
/// ambulance call - so seeing it means the emergency dispatch really happened
/// and the app must not do anything else. Seeing `CONFIRMING` means the backend
/// is waiting for the driver's answer and a response is still owed.
enum AccidentStatus {
  /// The row was created but no decision has been taken yet. In practice the
  /// report response rarely shows this, because `reportAccident` moves the
  /// accident on before it answers.
  detected,

  /// The backend is asking the driver "Are you OK?" and is waiting for an
  /// answer. The app owes it a response; the alert is not out yet.
  confirming,

  /// Confirmed as a real accident while the full alert is being dispatched.
  /// An intermediate state inside `AccidentService.triggerFullEmergencyAlert`.
  confirmed,

  /// The driver answered that they are OK. The backend sends an information
  /// SMS and email to the contacts and deliberately does **not** call an
  /// ambulance.
  driverOk,

  /// Reserved by the backend for a future manual cancel. The app treats it as
  /// "nothing further will happen", which is the only safe reading.
  cancelled,

  /// The full emergency alert was dispatched: contacts notified and an
  /// ambulance call placed.
  alertSent;

  /// The name the backend writes on the wire.
  ///
  /// `Accident.status` is `@Enumerated(EnumType.STRING)`, so comparison is
  /// against exactly these words. Spelling them here means the report and
  /// response code never builds its own map.
  String get wireName => switch (this) {
    AccidentStatus.detected => 'DETECTED',
    AccidentStatus.confirming => 'CONFIRMING',
    AccidentStatus.confirmed => 'CONFIRMED',
    AccidentStatus.driverOk => 'DRIVER_OK',
    AccidentStatus.cancelled => 'CANCELLED',
    AccidentStatus.alertSent => 'ALERT_SENT',
  };

  /// Reads a status the backend sent, or null when the word is not one this
  /// app knows.
  ///
  /// Null rather than a default, because guessing a status is guessing whether
  /// an ambulance was called. A caller that cannot read the status has to say
  /// so, which is what `RecordedAccident.fromJson` does with it.
  static AccidentStatus? fromWireName(Object? value) {
    if (value is! String) {
      return null;
    }

    final String trimmed = value.trim().toUpperCase();

    for (final AccidentStatus status in AccidentStatus.values) {
      if (status.wireName == trimmed) {
        return status;
      }
    }

    return null;
  }

  /// Short label for the driver-facing panel.
  String get label => switch (this) {
    AccidentStatus.detected => 'Detected',
    AccidentStatus.confirming => 'Waiting for your answer',
    AccidentStatus.confirmed => 'Confirmed',
    AccidentStatus.driverOk => 'You said you were OK',
    AccidentStatus.cancelled => 'Cancelled',
    AccidentStatus.alertSent => 'Emergency alert sent',
  };

  /// One sentence saying what this status means for the driver.
  String get explanation => switch (this) {
    AccidentStatus.detected =>
      'The backend has recorded the accident but has not decided what to do '
          'yet.',
    AccidentStatus.confirming =>
      'The backend is waiting to be told whether you are OK. It will send the '
          'emergency alert if it does not hear from you.',
    AccidentStatus.confirmed =>
      'The backend has confirmed the accident and is sending the emergency '
          'alert now.',
    AccidentStatus.driverOk =>
      'You answered that you were OK. Your contacts were sent an information '
          'message and no ambulance was called.',
    AccidentStatus.cancelled =>
      'This accident was cancelled by the system. Nothing further will be '
          'sent for it.',
    AccidentStatus.alertSent =>
      'The emergency alert has gone out: your contacts were notified and an '
          'ambulance call was placed.',
  };

  /// Whether the full emergency alert has already been dispatched.
  ///
  /// True for [alertSent] only. `AccidentService` sets it as the last step of
  /// `triggerFullEmergencyAlert`, so this is a statement about what has already
  /// happened, not about what will.
  bool get hasDispatchedAlert => this == AccidentStatus.alertSent;

  /// Whether the backend is still waiting on the driver.
  ///
  /// The one status where the app still owes the backend an answer.
  bool get awaitsDriverResponse => this == AccidentStatus.confirming;

  /// Whether nothing further will happen for this accident.
  bool get isResolved => switch (this) {
    AccidentStatus.driverOk ||
    AccidentStatus.cancelled ||
    AccidentStatus.alertSent => true,
    AccidentStatus.detected ||
    AccidentStatus.confirming ||
    AccidentStatus.confirmed => false,
  };
}
