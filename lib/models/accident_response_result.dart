import 'api_exception.dart';
import 'recorded_accident.dart';

/// What came back from answering the "Are you OK?" prompt.
///
/// Deliberately narrower than `AccidentAlertOutcome`: once an accident exists on
/// the server, a failed answer cannot dispatch a duplicate alert the way a
/// retried report could - `AccidentService.processDriverResponse` ignores an
/// answer for an accident that has left `CONFIRMING`. So this type only has to
/// say whether the server confirmed the answer or not.
enum AccidentResponseOutcome {
  /// The server processed the answer and returned the accident it updated.
  accepted,

  /// The server was not reached, did not answer, or answered a 5xx. Nothing may
  /// be presumed about what it did.
  unknown,

  /// The server answered 2xx with a body that could not be read. The accident
  /// exists, but its new state was not confirmed here.
  unreadable,

  /// The app never sent anything, because there was nothing to answer for.
  notSent,
}

/// The result of one answer to the confirmation prompt.
///
/// Carries the server's own record of the accident when it could be read,
/// because that record is the only honest source of what happens next: whether
/// the alert went out, whether the server is still asking, or whether the driver
/// is recorded as OK.
class AccidentResponseResult {
  const AccidentResponseResult._({
    required this.outcome,
    this.accident,
    this.failure,
    this.explanation,
  });

  /// The server accepted the answer and returned the updated accident.
  const AccidentResponseResult.accepted(RecordedAccident accident)
    : this._(outcome: AccidentResponseOutcome.accepted, accident: accident);

  /// The server could not be reached, or answered a 5xx.
  const AccidentResponseResult.unknown({ApiException? failure})
    : this._(outcome: AccidentResponseOutcome.unknown, failure: failure);

  /// A 2xx whose body could not be understood.
  const AccidentResponseResult.unreadable({ApiException? failure})
    : this._(outcome: AccidentResponseOutcome.unreadable, failure: failure);

  /// Nothing was sent, for the reason in [explanation].
  const AccidentResponseResult.notSent({required String explanation})
    : this._(
        outcome: AccidentResponseOutcome.notSent,
        explanation: explanation,
      );

  /// Which of the four outcomes this is.
  final AccidentResponseOutcome outcome;

  /// The accident as the server now holds it, for [accepted] only.
  final RecordedAccident? accident;

  /// The failure behind [unknown] or [unreadable], when there was one.
  final ApiException? failure;

  /// Why nothing was sent, for [notSent] only.
  final String? explanation;

  /// Whether the server confirmed the answer.
  bool get wasAccepted => outcome == AccidentResponseOutcome.accepted;

  /// Whether the server has already dispatched the full emergency alert.
  bool get hasDispatchedAlert => accident?.hasDispatchedAlert ?? false;

  /// Whether the server is still waiting for an answer.
  bool get stillAsking => accident?.awaitsDriverResponse ?? false;

  /// A sentence for the driver describing this outcome.
  String get summary {
    switch (outcome) {
      case AccidentResponseOutcome.accepted:
        final RecordedAccident record = accident!;
        if (record.hasDispatchedAlert) {
          return 'The emergency alert has been sent: your contacts were '
              'notified and an ambulance call was placed.';
        }
        return 'The server recorded your answer. ${record.status.explanation}';
      case AccidentResponseOutcome.unknown:
        return 'Your answer was sent, but the server did not confirm what it '
            'did with it. Check the accident record before assuming nothing '
            'is happening.';
      case AccidentResponseOutcome.unreadable:
        return 'The server took the answer but sent a record that could not be '
            'read, so what happened next is not confirmed here.';
      case AccidentResponseOutcome.notSent:
        final String? reason = explanation;
        if (reason == null || reason.trim().isEmpty) {
          return 'Nothing was sent, because there was no accident to answer '
              'for.';
        }
        return reason;
    }
  }

  @override
  String toString() => 'AccidentResponseResult(${outcome.name})';
}
