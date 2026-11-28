import '../models/api_response.dart';
import '../models/emergency_contact.dart';
import '../models/emergency_contact_draft.dart';
import 'api_client.dart';
import 'api_endpoints.dart';
import 'api_error_mapper.dart';

/// Everything the app does about a driver's emergency contacts.
///
/// The contract, read from `EmergencyContactController`:
///
/// * `GET /api/contact/driver/{driverId}` returns the driver's **active**
///   contacts, ordered by priority, inside the usual `ApiResponse` envelope.
/// * `POST /api/contact/add` takes an `EmergencyContactRequest` and returns
///   the created contact with 201.
/// * `DELETE /api/contact/{id}` permanently removes one contact.
///
/// All three require a token, which [ApiClient] attaches from the session.
/// Failures are left as [ApiException] for the screens to present - this class
/// does not decide what the driver is told.
class EmergencyContactService {
  EmergencyContactService({required this.apiClient});

  /// The app's HTTP entry point.
  final ApiClient apiClient;

  /// The driver's active contacts, in the backend's priority order.
  ///
  /// A contact the backend cannot describe completely is dropped rather than
  /// failing the list - one odd row should not hide the rest.
  Future<List<EmergencyContact>> contactsFor(int driverId) async {
    final ApiResponse response = await apiClient.get(
      ApiEndpoints.emergencyContactsForDriver(driverId),
    );

    final List<Map<String, dynamic>>? rows = response.listData;

    if (rows == null) {
      // A 2xx that carries no list means the envelope was not what the
      // endpoint promises, which is a server problem, not an empty address
      // book.
      throw ApiErrorMapper.unreadableResponse;
    }

    return rows
        .map(EmergencyContact.fromJson)
        .whereType<EmergencyContact>()
        .toList(growable: false);
  }

  /// Adds a contact for [driverId] and returns it as the backend stored it.
  ///
  /// The driver id comes from the caller's session, so this can only ever
  /// write a contact onto the signed-in driver.
  Future<EmergencyContact> add(
    int driverId,
    EmergencyContactDraft draft,
  ) async {
    final ApiResponse response = await apiClient.post(
      ApiEndpoints.emergencyContactAdd,
      body: draft.toJson(driverId),
    );

    final Map<String, dynamic>? data = response.objectData;

    if (data == null) {
      throw ApiErrorMapper.unreadableResponse;
    }

    final EmergencyContact? contact = EmergencyContact.fromJson(data);

    if (contact == null) {
      throw ApiErrorMapper.unreadableResponse;
    }

    return contact;
  }

  /// Permanently removes one contact.
  ///
  /// The backend answers with the standard envelope and no payload, so there
  /// is nothing to return.
  Future<void> remove(int contactId) async {
    await apiClient.delete(ApiEndpoints.emergencyContact(contactId));
  }
}
