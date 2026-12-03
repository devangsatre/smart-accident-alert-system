import '../models/accident_history_entry.dart';
import '../models/api_response.dart';
import 'api_client.dart';
import 'api_endpoints.dart';
import 'api_error_mapper.dart';

/// Reads the signed-in driver's accident history.
///
/// One endpoint, one job: `GET /api/accident/history?driverId=` answers with
/// `ApiResponse<List<AccidentResponse>>`, newest first, already scoped to the
/// caller by `OwnershipGuard.resolveDriver`. This class turns that into
/// [AccidentHistoryEntry] values and leaves every failure as an
/// `ApiException` for the screen to present - it does not decide what a driver
/// is told when a read fails.
///
/// Read-only by construction. There is no report or respond path here: those
/// live in `AccidentAlertService` and `AccidentResponseService`, and mixing
/// "may be repeated freely" with "may be sent at most once" behind one object
/// is how the wrong rule gets applied to the wrong action.
class AccidentHistoryService {
  AccidentHistoryService({required this.apiClient});

  /// The app's HTTP entry point.
  final ApiClient apiClient;

  /// The history for [driverId].
  ///
  /// [driverId] must be the id from the caller's own session. The backend
  /// refuses a request naming anyone else with a 403, so a wrong id surfaces
  /// as `ApiFailureKind.unauthorized` rather than as a misleading empty list.
  ///
  /// An empty history is an empty list, not a failure - the backend sends
  /// `data: []` for a driver who has never crashed, and a row it cannot parse
  /// is dropped rather than taking the whole list down with it. A 2xx whose
  /// `data` is not a list at all is a server problem and is reported as one.
  Future<List<AccidentHistoryEntry>> historyFor(int driverId) async {
    final ApiResponse response = await apiClient.get(
      ApiEndpoints.accidentHistory(driverId),
    );

    final List<Map<String, dynamic>>? rows = response.listData;

    if (rows == null) {
      // `data: null` is not "no accidents" - the backend writes an explicit
      // empty array for that. A null here means the envelope was not the one
      // this endpoint promises.
      throw ApiErrorMapper.unreadableResponse;
    }

    return rows
        .map(AccidentHistoryEntry.fromJson)
        .whereType<AccidentHistoryEntry>()
        .toList(growable: false);
  }
}
