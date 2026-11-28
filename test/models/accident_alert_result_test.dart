import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/accident_alert_result.dart';
import 'package:accident_alert_app/models/api_exception.dart';
import 'package:accident_alert_app/models/recorded_accident.dart';

import '../helpers/accident_test_data.dart';

void main() {
  group('accepted', () {
    test('carries the record and is not unknown', () {
      final RecordedAccident accident = RecordedAccident.fromJson(
        accidentJson(status: 'CONFIRMING'),
      )!;

      final AccidentAlertResult result = AccidentAlertResult.accepted(accident);

      expect(result.outcome, AccidentAlertOutcome.accepted);
      expect(result.wasAccepted, isTrue);
      expect(result.isUnknown, isFalse);
      expect(result.automaticRetryIsUnsafe, isFalse);
      expect(result.awaitsDriverResponse, isTrue);
    });

    test('reports a dispatched alert when the status says so', () {
      final RecordedAccident accident = RecordedAccident.fromJson(
        accidentJson(status: 'ALERT_SENT'),
      )!;

      final AccidentAlertResult result = AccidentAlertResult.accepted(accident);

      expect(result.hasDispatchedAlert, isTrue);
      expect(result.summary, contains('emergency alert has been sent'));
    });

    test('says the server is waiting when the status is CONFIRMING', () {
      final RecordedAccident accident = RecordedAccident.fromJson(
        accidentJson(status: 'CONFIRMING'),
      )!;

      expect(
        AccidentAlertResult.accepted(accident).summary,
        contains('waiting'),
      );
    });
  });

  group('unknown', () {
    test('is never treated as a failure or a success', () {
      const AccidentAlertResult result = AccidentAlertResult.unknown();

      expect(result.outcome, AccidentAlertOutcome.unknown);
      expect(result.isUnknown, isTrue);
      expect(result.wasAccepted, isFalse);
      // Not "known not to have happened" either - nothing is known.
      expect(result.isKnownNotToHaveHappened, isFalse);
    });

    test('forbids an automatic retry', () {
      const AccidentAlertResult result = AccidentAlertResult.unknown();

      expect(result.automaticRetryIsUnsafe, isTrue);
    });

    test('keeps the failure for diagnostics without acting on it', () {
      const ApiException failure = ApiException(
        kind: ApiFailureKind.server,
        message: 'boom',
        statusCode: 500,
      );

      const AccidentAlertResult result = AccidentAlertResult.unknown(
        failure: failure,
      );

      expect(result.failure, same(failure));
      expect(result.isUnknown, isTrue);
    });

    test(
      'the driver-facing summary says the outcome could not be confirmed',
      () {
        const AccidentAlertResult result = AccidentAlertResult.unknown();

        expect(result.summary, contains('did not confirm'));
        expect(result.summary, contains('may or may not'));
        expect(result.summary, contains('Do not send it again'));
      },
    );
  });

  group('rejected', () {
    test('is known not to have happened', () {
      const AccidentAlertResult result = AccidentAlertResult.rejected(
        failure: ApiException(
          kind: ApiFailureKind.validation,
          message: 'Latitude is required',
          statusCode: 400,
        ),
      );

      expect(result.outcome, AccidentAlertOutcome.rejected);
      expect(result.isKnownNotToHaveHappened, isTrue);
      expect(result.isUnknown, isFalse);
      expect(result.automaticRetryIsUnsafe, isFalse);
    });

    test('the summary carries the backend\'s own wording', () {
      const AccidentAlertResult result = AccidentAlertResult.rejected(
        failure: ApiException(
          kind: ApiFailureKind.validation,
          message: 'Latitude is required',
          statusCode: 400,
        ),
      );

      expect(result.summary, contains('Latitude is required'));
    });
  });

  group('notSent', () {
    test('is known not to have happened and carries the reason', () {
      const AccidentAlertResult result = AccidentAlertResult.notSent(
        explanation: 'no GPS position',
      );

      expect(result.outcome, AccidentAlertOutcome.notSent);
      expect(result.isKnownNotToHaveHappened, isTrue);
      expect(result.isUnknown, isFalse);
      expect(result.summary, 'no GPS position');
    });

    test('falls back to a plain sentence when no reason is given', () {
      const AccidentAlertResult result = AccidentAlertResult.notSent(
        explanation: '',
      );

      expect(result.summary, isNotEmpty);
    });
  });
}
