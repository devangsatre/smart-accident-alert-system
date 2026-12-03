import 'accident_alert_result.dart';
import 'accident_response_result.dart';
import 'confirmation_phase.dart';
import 'detected_impact.dart';

/// The finished result of one "Are you OK?" flow.
///
/// Carries both halves of the outcome because they can differ: the report may
/// have been accepted while the answer to it failed. A driver reading this needs
/// to know which of those happened, so a single tick would not do.
class ConfirmationOutcome {
  const ConfirmationOutcome({
    required this.answer,
    required this.impact,
    this.reportResult,
    this.responseResult,
    this.isSimulated = false,
  });

  /// What the driver did, or that the countdown expired.
  final ConfirmationAnswer answer;

  /// The impact the flow was asking about.
  final DetectedImpact impact;

  /// What the backend said to the report, when a report was sent.
  ///
  /// Null for [ConfirmationAnswer.ok] - I'M OK sends no report at all - and for
  /// a simulated impact, which never reaches the network.
  final AccidentAlertResult? reportResult;

  /// What the backend said to the answer, when one was sent.
  ///
  /// Usually null: the report above is what creates an accident, and the server
  /// has not yet asked the driver anything for it. Present only when the server
  /// answered the report with an accident still in `CONFIRMING`, which is the
  /// one case where the answer is owed separately.
  final AccidentResponseResult? responseResult;

  /// Whether this flow was driven by the test button rather than a real
  /// sensor reading.
  ///
  /// Load-bearing for safety, not diagnostics. A simulated flow never sends
  /// anything, and every sentence this outcome produces says so. A driver must
  /// never be able to mistake a rehearsal for a real report.
  final bool isSimulated;

  /// Whether the driver cancelled the alert by saying they were OK.
  bool get wasCancelledByDriver => answer == ConfirmationAnswer.ok;

  /// Whether an emergency escalation was attempted.
  ///
  /// True for NEED HELP and for the countdown expiring - both ask the server to
  /// raise the alert.
  bool get didRequestHelp => answer.requestsHelp;

  /// Whether the backend confirmed that the full alert went out.
  bool get hasDispatchedAlert =>
      responseResult?.hasDispatchedAlert ??
      reportResult?.hasDispatchedAlert ??
      false;

  /// Whether the report's outcome could not be determined.
  ///
  /// The dangerous case, and the reason this flow never retries: a 5xx or a
  /// timeout can sit on top of a committed accident and a placed ambulance
  /// call. See [AccidentAlertResult].
  bool get isOutcomeUnknown => reportResult?.isUnknown ?? false;

  /// Whether the report was confirmed to have changed nothing.
  bool get isKnownNotToHaveHappened =>
      reportResult?.isKnownNotToHaveHappened ?? false;

  /// One sentence telling the driver exactly what happened.
  ///
  /// Ordered by what the driver most needs to know: whether this was real at
  /// all, then whether help was asked for, then what the server did. A
  /// simulated flow short-circuits to the top so a rehearsal can never be read
  /// as an emergency.
  String get summary {
    if (isSimulated) {
      if (wasCancelledByDriver) {
        return 'Test run. You said you were OK, so nothing was sent - no '
            'report, no message and no ambulance call. Nothing about this was '
            'real.';
      }
      return 'Test run. A real accident would now be reported, and your '
          'emergency contacts would be alerted. Nothing was sent and no call '
          'was placed.';
    }

    if (wasCancelledByDriver) {
      return 'You said you are OK, so nothing was reported and no alert was '
          'raised. No ambulance is coming.';
    }

    final AccidentAlertResult? report = reportResult;

    if (report == null) {
      return 'Your answer was not sent, because there was no report to attach '
          'it to. Contact the emergency services directly if you need help.';
    }

    return report.summary;
  }

  @override
  String toString() =>
      'ConfirmationOutcome(${answer.name}, simulated: $isSimulated)';
}
