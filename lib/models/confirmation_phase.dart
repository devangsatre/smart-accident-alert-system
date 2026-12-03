/// What the "Are you OK?" flow is doing right now.
///
/// Four phases rather than a boolean, because the screen must be able to tell
/// "waiting for you" apart from "already decided" - the buttons have to stop
/// accepting taps the instant the countdown ends, or a second answer would be
/// sent for an accident that is already resolved.
enum ConfirmationPhase {
  /// No accident is being asked about. The screen is not shown.
  idle,

  /// The countdown is running and the driver has not answered yet.
  asking,

  /// An answer was accepted and the report/response round trip is in flight.
  ///
  /// Buttons are disabled here. This is the duplicate-submission guard: a
  /// double tap on NEED HELP during this phase would otherwise file two
  /// reports and could place two ambulance calls.
  submitting,

  /// The flow has finished, for better or worse. The outcome is held by the
  /// controller as a `ConfirmationOutcome`.
  resolved;

  /// Whether the countdown is running and an answer is still wanted.
  bool get isAsking => this == ConfirmationPhase.asking;

  /// Whether the flow is over and can be dismissed.
  bool get isFinished =>
      this == ConfirmationPhase.resolved || this == ConfirmationPhase.idle;
}

/// What the driver did, or what happened when they did nothing.
enum ConfirmationAnswer {
  /// No answer yet.
  none,

  /// The driver tapped I'M OK. Nothing is reported and no alert is raised.
  ok,

  /// The driver tapped NEED HELP. The accident is reported and escalated.
  needHelp,

  /// The countdown reached zero. Treated exactly like NEED HELP by the
  /// backend, which counts it as one unanswered prompt.
  timeout;

  /// Whether this answer asks the server to raise the emergency alert.
  bool get requestsHelp =>
      this == ConfirmationAnswer.needHelp || this == ConfirmationAnswer.timeout;

  /// The word the backend expects in `DriverResponseRequest.response`.
  ///
  /// Null for [none], which is not a response the server accepts - it is the
  /// absence of one, and sending it would be a lie.
  String? get wireName => switch (this) {
    ConfirmationAnswer.ok => 'OK',
    ConfirmationAnswer.needHelp => 'NEED_HELP',
    ConfirmationAnswer.timeout => 'TIMEOUT',
    ConfirmationAnswer.none => null,
  };

  /// Whether the driver answered this themselves, rather than it happening.
  bool get isDriverDecision =>
      this == ConfirmationAnswer.ok || this == ConfirmationAnswer.needHelp;
}
