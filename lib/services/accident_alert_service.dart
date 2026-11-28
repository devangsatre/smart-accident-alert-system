import '../models/accident_alert_result.dart';
import '../models/accident_report_request.dart';
import '../models/api_exception.dart';
import '../models/api_response.dart';
import '../models/detected_impact.dart';
import '../models/recorded_accident.dart';
import 'api_client.dart';
import 'api_endpoints.dart';
import 'api_error_mapper.dart';

/// Reports one detected accident to the backend, once.
///
/// This is the first and only place in the app that can reach
/// `POST /api/accident/report`, the endpoint the backend calls "the most
/// critical in the system". Everything about the class follows from what that
/// endpoint does and from ANALYSIS.md finding F1: it commits the accident and
/// dispatches the emergency alert *before* it answers, and its response can fail
/// to serialise after both have happened.
///
/// Therefore:
///
/// * [report] is called **once** per accident. There is no loop, no backoff and
///   no internal retry, because a second report is a second accident row and a
///   second ambulance call. The method's result says plainly whether the
///   outcome is known.
/// * A 5xx, a timeout and a transport failure are all reported as
///   [AccidentAlertOutcome.unknown] rather than as errors. None of them prove
///   the backend did not act, so none of them may be presented as "it failed".
/// * Only a 4xx the backend answered on purpose, and an impact that cannot be
///   built into a request at all, are known to have changed nothing.
///
/// The decision about *when* to report - that the driver has confirmed the
/// accident - belongs to `AccidentAlertController`. This class only carries it
/// out and reports the outcome honestly.
class AccidentAlertService {
  AccidentAlertService({required this.apiClient});

  /// The app's HTTP entry point.
  final ApiClient apiClient;

  /// Reports [impact], filing it against [driverId].
  ///
  /// Makes at most one request. The returned [AccidentAlertResult] is one of the
  /// four outcomes and never throws: a failure the caller has to act on is not
  /// a useful thing to raise here, because the action is a decision - "is anyone
  /// coming?" - that belongs on the screen, not in an exception.
  Future<AccidentAlertResult> report({
    required int driverId,
    required DetectedImpact impact,
  }) async {
    final AccidentReportRequest? request = AccidentReportRequest.fromImpact(
      driverId: driverId,
      impact: impact,
    );

    if (request == null) {
      // No GPS fix. The endpoint requires coordinates and there is no honest
      // substitute for them, so nothing is sent and the driver is told the
      // location is what stopped it.
      return const AccidentAlertResult.notSent(
        explanation:
            'Nothing was sent, because the impact has no GPS position '
            'attached. The server requires coordinates to report an accident, '
            'and a made-up position would send help to the wrong place.',
      );
    }

    try {
      final ApiResponse response = await apiClient.post(
        ApiEndpoints.accidentReport,
        body: request.toJson(),
      );

      final Map<String, dynamic>? data = response.objectData;
      final RecordedAccident? accident = data == null
          ? null
          : RecordedAccident.fromJson(data);

      if (accident == null) {
        // A 2xx whose body could not be understood. The backend may well have
        // recorded the accident and sent the alert - the body it could not
        // finish serialising is the same lazy association F1 describes - so
        // this is an unknown outcome, not a parse error to swallow.
        return const AccidentAlertResult.unknown();
      }

      return AccidentAlertResult.accepted(accident);
    } on ApiException catch (error) {
      return _resultFor(error);
    }
  }

  /// Classifies a failure into the outcome that matches what is knowable.
  ///
  /// The split is by whether the backend is known to have considered the
  /// request:
  ///
  /// * [ApiFailureKind.network] and [ApiFailureKind.timeout] - the request may
  ///   have reached the server and been acted on before the answer was lost.
  /// * [ApiFailureKind.server] - a 5xx. F1's exact case: the accident is
  ///   committed and the alert is sent before this is returned.
  /// * [ApiFailureKind.unknown] - an unexpected status or an unparseable error
  ///   body. Treated as unknown for the same reason as a 5xx: absence of a
  ///   clear refusal is not evidence that nothing happened.
  ///
  /// Only a validation failure, a rejected session, a missing driver or a
  /// duplicate is a deliberate refusal that recorded nothing. An unauthorised
  /// request is refused by the security filter before the controller runs, and
  /// a 400 is rejected by bean validation before the body is stored - so both
  /// are safe to call "not done".
  static AccidentAlertResult _resultFor(ApiException error) {
    switch (error.kind) {
      case ApiFailureKind.validation:
      case ApiFailureKind.unauthorized:
      case ApiFailureKind.notFound:
      case ApiFailureKind.duplicate:
        return AccidentAlertResult.rejected(failure: error);

      case ApiFailureKind.network:
      case ApiFailureKind.timeout:
      case ApiFailureKind.server:
      case ApiFailureKind.unknown:
        return AccidentAlertResult.unknown(failure: error);
    }
  }

  /// Turns a transport or parse failure into an [ApiException], for symmetry
  /// with the other services.
  ///
  /// `ApiClient` already raises one, so this exists only so a caller that
  /// catches something else gets the same shape. It is not used by [report],
  /// which catches [ApiException] directly.
  static ApiException unreadable() => ApiErrorMapper.unreadableResponse;
}
