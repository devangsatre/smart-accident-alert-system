import 'api_exception.dart';
import 'recorded_accident.dart';

/// What came back from a report, in the only three outcomes that matter.
///
/// Collapsing the possible responses into three cases is the whole point of this
/// type, because the backend's report endpoint is not a normal request. ANALYSIS.md
/// finding F1 records the shape:
/// `AccidentController.reportAccident` returns the `Accident` entity, Jackson
/// cannot serialise its lazy `driver` association once the session has closed
/// (`spring.jpa.open-in-view=false`), and so the endpoint answers **500 after**
/// the accident row is committed and **after** `AlertService.sendFullEmergencyAlert`
/// has sent the SMS, email, WhatsApp and placed the ambulance call.
///
/// A 500 is therefore not a failure. It is an unknown outcome that may include
/// a placed ambulance call, and a client that treats it as "try again" can file
/// a second accident and place a second call. So:
///
/// * [accepted] - the backend answered with a record. What happened is known.
/// * [unknown] - a 5xx, a timeout, or a transport failure. The request may or
///   may not have been processed, and it may or may not have dialled an
///   ambulance. Nothing may be retried automatically; a human has to decide.
/// * [rejected] - a 4xx the backend answered deliberately (bad fields, rejected
///   token, unknown driver). It refused the request before recording anything,
///   so nothing happened and nothing needs checking.
///
/// A fourth case, [notSent], covers the one failure that happens before any
/// request is made: an impact with no GPS fix cannot be reported at all, because
/// the endpoint requires coordinates.
enum AccidentAlertOutcome {
  /// The backend accepted the report and answered with a record.
  accepted,

  /// The outcome could not be determined: 5xx, timeout, or no connection.
  ///
  /// The dangerous case, and the reason this type exists. See the class comment.
  unknown,

  /// The backend refused the request without recording anything.
  rejected,

  /// The app could not build a valid report, so nothing was sent.
  notSent,
}

/// The result of one attempt to report an accident.
///
/// An attempt happens once and is never repeated automatically:
/// `AccidentAlertController` calls `AccidentAlertService.report` a single time
/// and hands the outcome to the screen. This type carries enough for the screen
/// to say honestly which of the three things happened, and deliberately carries
/// no "retry" affordance for the [AccidentAlertOutcome.unknown] case.
class AccidentAlertResult {
  const AccidentAlertResult._({
    required this.outcome,
    this.accident,
    this.failure,
    this.explanation,
  });

  /// The backend accepted the report and returned [accident].
  const AccidentAlertResult.accepted(RecordedAccident accident)
    : this._(outcome: AccidentAlertOutcome.accepted, accident: accident);

  /// The outcome is genuinely unknown and must not be retried automatically.
  ///
  /// [failure] is the [ApiException] that caused it, when there was one. It is
  /// kept for diagnostics and wording, never acted on.
  const AccidentAlertResult.unknown({ApiException? failure})
    : this._(outcome: AccidentAlertOutcome.unknown, failure: failure);

  /// The backend refused the request and recorded nothing.
  const AccidentAlertResult.rejected({required ApiException failure})
    : this._(outcome: AccidentAlertOutcome.rejected, failure: failure);

  /// The app never sent anything, for the reason in [explanation].
  const AccidentAlertResult.notSent({required String explanation})
    : this._(outcome: AccidentAlertOutcome.notSent, explanation: explanation);

  /// Which of the four outcomes this is.
  final AccidentAlertOutcome outcome;

  /// The record the backend returned, for [AccidentAlertOutcome.accepted] only.
  final RecordedAccident? accident;

  /// The failure behind [AccidentAlertOutcome.unknown] or
  /// [AccidentAlertOutcome.rejected], when there was one.
  final ApiException? failure;

  /// Why nothing was sent, for [AccidentAlertOutcome.notSent] only.
  final String? explanation;

  /// Whether the outcome of the report is genuinely unknown.
  ///
  /// True for a 5xx, a timeout, and any transport failure, because none of them
  /// prove the backend did not act: it may have committed the accident and
  /// dispatched the alert before the response was lost. A caller must treat this
  /// as "someone has to check", never as "it failed, try again".
  bool get isUnknown => outcome == AccidentAlertOutcome.unknown;

  /// Whether the backend accepted the report.
  bool get wasAccepted => outcome == AccidentAlertOutcome.accepted;

  /// Whether the app knows for certain that nothing was reported.
  ///
  /// True only for a deliberate refusal, or for an impact that could not be
  /// built into a request. In both cases no accident row was written and no
  /// alert was sent, so the driver can safely be told the report did not
  /// happen.
  bool get isKnownNotToHaveHappened =>
      outcome == AccidentAlertOutcome.rejected ||
      outcome == AccidentAlertOutcome.notSent;

  /// Whether the backend is waiting for the driver to answer "Are you OK?".
  bool get awaitsDriverResponse => accident?.awaitsDriverResponse ?? false;

  /// Whether the emergency alert has already been dispatched.
  bool get hasDispatchedAlert => accident?.hasDispatchedAlert ?? false;

  /// Whether resending this report automatically is unsafe.
  ///
  /// Always true for [isUnknown], and it is the one rule this class exists to
  /// enforce: a 5xx or a timeout can sit on top of a committed accident and a
  /// placed ambulance call, so a retry risks a second one. The value is fixed
  /// rather than computed from the failure kind, because even a transport error
  /// may have reached the server before the connection dropped.
  bool get automaticRetryIsUnsafe => isUnknown;

  /// A sentence for the driver describing this outcome.
  ///
  /// Written so the unknown case cannot be read as either success or failure:
  /// the copy says the outcome could not be confirmed and tells the driver what
  /// to do about it, because "the app is not sure whether an ambulance is
  /// coming" is the actual situation and softening it would be the most
  /// dangerous wording in the app.
  String get summary {
    switch (outcome) {
      case AccidentAlertOutcome.accepted:
        final RecordedAccident record = accident!;
        if (record.hasDispatchedAlert) {
          return 'The emergency alert has been sent: your contacts were '
              'notified and an ambulance call was placed.';
        }
        if (record.awaitsDriverResponse) {
          return 'The accident was reported. The server is waiting to hear '
              'whether you are OK.';
        }
        return 'The accident was reported. ${record.status.explanation}';

      case AccidentAlertOutcome.unknown:
        return 'The accident was sent, but the server did not confirm what it '
            'did with it. It may or may not have recorded the accident, and it '
            'may or may not have sent the emergency alert. Do not send it '
            'again from here - check with your contacts, or contact the '
            'emergency services directly.';

      case AccidentAlertOutcome.rejected:
        return 'The server refused the report and recorded nothing: '
            '${failure?.message ?? 'the request was not accepted.'}';

      case AccidentAlertOutcome.notSent:
        // An empty explanation is treated as none at all, so the driver never
        // gets a blank panel where a sentence should be.
        final String? reason = explanation;
        if (reason == null || reason.trim().isEmpty) {
          return 'Nothing was sent, because the report was not complete.';
        }
        return reason;
    }
  }

  @override
  String toString() => 'AccidentAlertResult(${outcome.name})';
}
