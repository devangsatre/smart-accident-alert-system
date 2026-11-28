/// The body sent to `POST /api/contact/add`.
///
/// Mirrors `com.accident.alert.dto.EmergencyContactRequest` exactly, including
/// the validation the backend enforces, so the client-side checks and the
/// server-side checks agree:
///
/// * `driverId` is added by [toJson] from the signed-in session, never typed
/// * `contactName` is required
/// * `contactPhone` must be exactly 10 digits
/// * `contactEmail` is optional and must look like an address when present
/// * `relationship` is optional free text
/// * `priority` must be between 1 and 5
///
/// Optional fields are omitted when blank rather than sent as empty strings,
/// matching how registration behaves, so the backend stores null.
class EmergencyContactDraft {
  const EmergencyContactDraft({
    required this.contactName,
    required this.contactPhone,
    this.contactEmail,
    this.relationship,
    this.priority = 1,
  });

  /// Name of the person to contact.
  final String contactName;

  /// 10-digit mobile number, digits only.
  final String contactPhone;

  /// Optional email address.
  final String? contactEmail;

  /// Optional free text, for example `wife`, `neighbour`, `doctor`.
  final String? relationship;

  /// Notification order, 1-5. 1 is contacted first.
  final int priority;

  /// The JSON body for the add endpoint.
  ///
  /// [driverId] comes from the session, so the client can only ever add a
  /// contact for the driver it is signed in as.
  Map<String, dynamic> toJson(int driverId) {
    final Map<String, dynamic> body = <String, dynamic>{
      'driverId': driverId,
      'contactName': contactName.trim(),
      'contactPhone': contactPhone.trim(),
      'priority': priority,
    };

    final String? email = _trimmedOrNull(contactEmail);
    if (email != null) {
      body['contactEmail'] = email;
    }

    final String? relationshipText = _trimmedOrNull(relationship);
    if (relationshipText != null) {
      body['relationship'] = relationshipText;
    }

    return body;
  }

  static String? _trimmedOrNull(String? value) {
    final String? trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
