import '../models/api_exception.dart';
import '../models/api_response.dart';
import '../models/driver_profile.dart';
import '../models/driver_profile_update.dart';
import 'api_client.dart';
import 'api_endpoints.dart';
import 'api_error_mapper.dart';

/// Reading and updating the signed-in driver's own profile.
///
/// The contract, read from `DriverController`:
///
/// * `GET /api/driver/me` returns the caller's `DriverProfileResponse` inside
///   the usual `ApiResponse` envelope. Requires a token.
/// * `PUT /api/driver/me` replaces the four editable fields and returns the
///   stored profile, so the app can show what the server holds rather than
///   echoing what it sent.
///
/// Neither takes a driver id. The backend derives it from the verified JWT, so
/// this class has no way to ask about somebody else even if a caller passed the
/// wrong id - that is the whole point of the `/me` shape (ANALYSIS.md F5).
///
/// Failures are left as [ApiException] for the screen to present; this class
/// does not decide what the driver is told.
class DriverProfileService {
  DriverProfileService({required this.apiClient});

  /// The app's HTTP entry point.
  final ApiClient apiClient;

  /// The signed-in driver's profile, as the backend holds it.
  ///
  /// A 2xx that carries no profile object is refused rather than read as a
  /// blank profile: the endpoint promises a record, and rendering an empty
  /// card would hide that the response was wrong.
  Future<DriverProfile> load() async {
    final ApiResponse response = await apiClient.get(
      ApiEndpoints.driverProfile,
    );
    return _profileFrom(response);
  }

  /// Saves [update] and returns the profile as stored.
  ///
  /// The backend answers 400 for a rejected field (blank name, a phone that is
  /// not 10 digits, an unrecognised blood group) and 409 when the phone number
  /// already belongs to another driver. Both surface as [ApiException] carrying
  /// the backend's own wording, which the edit form shows above its fields.
  Future<DriverProfile> save(DriverProfileUpdate update) async {
    final ApiResponse response = await apiClient.put(
      ApiEndpoints.driverProfile,
      body: update.toJson(),
    );
    return _profileFrom(response);
  }

  /// Extracts a profile from a response, or fails in the shape the screens
  /// already handle.
  DriverProfile _profileFrom(ApiResponse response) {
    final Map<String, dynamic>? data = response.objectData;

    if (data == null) {
      throw ApiErrorMapper.unreadableResponse;
    }

    try {
      return DriverProfile.fromJson(data);
    } on FormatException {
      // The envelope was valid but the record inside it was not the shape
      // `DriverProfileResponse` is supposed to have.
      throw ApiErrorMapper.unreadableResponse;
    }
  }
}
