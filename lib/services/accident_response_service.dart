import '../models/accident_response_result.dart';
import '../models/api_exception.dart';
import '../models/api_response.dart';
import '../models/driver_response.dart';
import '../models/recorded_accident.dart';
import 'api_client.dart';
import 'api_endpoints.dart';

/// Sends the driver's answer to the backend's "Are you OK?" prompt.
///
/// Kept separate from `AccidentAlertService`, which files the report. The two
/// have different rules: a report creates the accident and can dispatch the
/// emergency alert in the same call, so it is sent at most once ever; this one
/// answers a prompt the server is already holding, and the server ignores an
/// answer to an accident that has already left `CONFIRMING`.
///
/// The client still sends each answer exactly once. "The server would ignore a
/// duplicate" describes the server's behaviour; it is not permission for the app
/// to be sloppy about what the driver actually said.
///
/// A timeout or 5xx is reported as [AccidentResponseOutcome.unknown] rather than
/// thrown, for the same reason the report path does it: the request may have
/// reached the server, and an app that said "it failed" would be wrong in the
/// one case that matters.
class AccidentResponseService {
  AccidentResponseService({required this.apiClient});

  /// The app's HTTP entry point.
  final ApiClient apiClient;

  /// Answers the prompt for [accidentId] with [response].
  ///
  /// Never throws: a failure the caller has to act on is a decision about what
  /// to tell the driver, which belongs on the screen, not in an exception.
  Future<AccidentResponseResult> respond({
    required int? accidentId,
    required DriverResponse response,
  }) async {
    if (accidentId == null) {
      // No accident was recorded, so there is no prompt to answer. Saying so is
      // more honest than sending an answer the server cannot attach to
      // anything.
      return const AccidentResponseResult.notSent(
        explanation:
            'There was no reported accident to answer for, so nothing was '
            'sent to the server.',
      );
    }

    try {
      final ApiResponse envelope = await apiClient.post(
        ApiEndpoints.accidentRespond,
        body: <String, dynamic>{
          'accidentId': accidentId,
          'response': response.wireName,
        },
      );

      final Map<String, dynamic>? data = envelope.objectData;
      final RecordedAccident? accident = data == null
          ? null
          : RecordedAccident.fromJson(data);

      if (accident == null) {
        // The server took the answer but its updated record could not be read.
        // The answer itself was accepted, so this is not a send failure - it is
        // a missing confirmation of what happened next.
        return const AccidentResponseResult.unreadable();
      }

      return AccidentResponseResult.accepted(accident);
    } on ApiException catch (error) {
      switch (error.kind) {
        case ApiFailureKind.network:
        case ApiFailureKind.timeout:
        case ApiFailureKind.server:
        case ApiFailureKind.unknown:
          return AccidentResponseResult.unknown(failure: error);

        case ApiFailureKind.validation:
        case ApiFailureKind.unauthorized:
        case ApiFailureKind.notFound:
        case ApiFailureKind.duplicate:
          // The server answered on purpose, and in each of these cases before
          // acting on the answer: a rejected body, a rejected token, an unknown
          // accident. None of them changed anything, so none is "unknown" - and
          // none dispatched an alert either.
          return AccidentResponseResult.notSent(explanation: error.message);
      }
    }
  }
}
