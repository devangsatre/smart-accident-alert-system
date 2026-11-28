import '../models/accident_delivery_status.dart';
import '../models/api_exception.dart';
import '../models/api_response.dart';
import 'api_client.dart';
import 'api_endpoints.dart';

/// Reads what the backend actually delivered for one accident.
///
/// This is a plain read by design. It changes nothing on the server, so unlike
/// the report path it may legitimately be retried, and the controller does
/// refresh it - a driver who is checking whether help was called is entitled to
/// ask again.
///
/// Failures are passed through as [ApiException] rather than collapsed into an
/// outcome type, because a failed read here means exactly what it says: the
/// panel could not be refreshed. The previous reading, if any, stays on screen
/// and the call is repeatable.
class AccidentDeliveryService {
  AccidentDeliveryService({required this.apiClient});

  /// The app's HTTP entry point.
  final ApiClient apiClient;

  /// The delivery status for [accidentId].
  ///
  /// Throws [ApiException] on any failure, including the 404 the backend
  /// returns for an unknown accident - that is a real answer ("no such
  /// accident") and the caller should be able to tell it from a network error.
  Future<AccidentDeliveryStatus> statusFor(int accidentId) async {
    final ApiResponse response = await apiClient.get(
      ApiEndpoints.accidentDeliveries(accidentId),
    );

    final Map<String, dynamic>? data = response.objectData;

    if (data == null) {
      // A 2xx with no object cannot be read as "nothing attempted" - the
      // backend sends an explicit empty list for that case, so anything else
      // is an envelope the app does not understand.
      throw const ApiException(
        kind: ApiFailureKind.unknown,
        message: 'The server sent a delivery status that could not be read.',
      );
    }

    final AccidentDeliveryStatus? status = AccidentDeliveryStatus.fromJson(
      data,
    );

    if (status == null) {
      throw const ApiException(
        kind: ApiFailureKind.unknown,
        message: 'The server sent a delivery status that could not be read.',
      );
    }

    return status;
  }
}
