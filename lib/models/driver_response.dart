/// How the driver answered the "Are you OK?" prompt.
///
/// The three values the backend's `DriverResponse` enum accepts on
/// `POST /api/accident/respond`. Spelling them here means the client never
/// builds the wire word at the call site, which is where a typo would turn a
/// deliberate "I need help" into an unparseable 400.
///
/// The distinction between [needHelp] and [timeout] is the whole reason the
/// backend added this field: the legacy `driverIsOk` boolean could not tell an
/// explicit request for help from silence, and those two need different
/// behaviour. [needHelp] escalates immediately whatever the attempt allowance
/// says, while [timeout] counts as one used attempt and only escalates once the
/// allowance is exhausted.
enum DriverResponse {
  /// The driver tapped I'M OK. Contacts get an information message; no
  /// ambulance is called.
  ok,

  /// The driver tapped NEED HELP. The backend escalates immediately.
  needHelp,

  /// The countdown ran out with no answer. Counts as one used attempt.
  timeout;

  /// The word the backend expects in `DriverResponseRequest.response`.
  String get wireName => switch (this) {
    DriverResponse.ok => 'OK',
    DriverResponse.needHelp => 'NEED_HELP',
    DriverResponse.timeout => 'TIMEOUT',
  };

  /// One line describing what this answer asks the server to do.
  ///
  /// Shown after the flow ends so the driver can see what was actually sent,
  /// rather than having to infer it from a tick.
  String get description => switch (this) {
    DriverResponse.ok =>
      'You said you are OK, so your contacts are sent an information message '
          'and no ambulance is called.',
    DriverResponse.needHelp =>
      'You asked for help, so the emergency alert is raised immediately.',
    DriverResponse.timeout =>
      'No answer arrived before the countdown ended, so the server treats it '
          'as one unanswered prompt.',
  };

  @override
  String toString() => 'DriverResponse($wireName)';
}
