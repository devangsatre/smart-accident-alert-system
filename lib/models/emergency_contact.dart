/// One emergency contact, as the backend returns it.
///
/// Mirrors `com.accident.alert.dto.EmergencyContactResponse` (which is what
/// `GET /api/contact/driver/{driverId}` puts in the `data` array):
///
/// ```json
/// {
///   "id": 3,
///   "driverId": 1,
///   "contactName": "Priya Sharma",
///   "contactPhone": "9123456789",
///   "contactEmail": "priya@gmail.com",
///   "relationship": "wife",
///   "priority": 1,
///   "isActive": true,
///   "addedAt": "2026-09-19T17:00:00"
/// }
/// ```
///
/// [priority] is the backend's notification order: 1 is contacted first. The
/// backend enforces 1-5, so the UI only ever offers that range.
class EmergencyContact {
  const EmergencyContact({
    required this.id,
    required this.driverId,
    required this.contactName,
    required this.contactPhone,
    required this.priority,
    required this.isActive,
    this.contactEmail,
    this.relationship,
    this.addedAt,
  });

  /// Builds a contact from one element of the list response.
  ///
  /// Returns null when the element lacks a field the screen needs, so one
  /// malformed row is dropped instead of taking down the whole list.
  static EmergencyContact? fromJson(Map<String, dynamic> json) {
    final int? id = _asInt(json['id']);
    final int? driverId = _asInt(json['driverId']);
    final String? name = _asText(json['contactName']);
    final String? phone = _asText(json['contactPhone']);

    if (id == null || driverId == null || name == null || phone == null) {
      return null;
    }

    return EmergencyContact(
      id: id,
      driverId: driverId,
      contactName: name,
      contactPhone: phone,
      contactEmail: _asText(json['contactEmail']),
      relationship: _asText(json['relationship']),
      priority: _asInt(json['priority']) ?? 1,
      isActive: json['isActive'] != false,
      addedAt: _asText(json['addedAt']) == null
          ? null
          : DateTime.tryParse(_asText(json['addedAt'])!),
    );
  }

  /// Primary key, used to delete this contact.
  final int id;

  /// The driver this contact belongs to.
  final int driverId;

  /// The contact's name.
  final String contactName;

  /// 10-digit phone number, as the backend stores it.
  final String contactPhone;

  /// Optional email address.
  final String? contactEmail;

  /// Free-text relationship, for example `wife` or `neighbour`.
  final String? relationship;

  /// Notification order, 1-5. Lower is contacted sooner.
  final int priority;

  /// Whether the backend still counts this contact when alerting.
  final bool isActive;

  /// When the contact was added, when the backend supplied it.
  final DateTime? addedAt;

  /// The digits, grouped for reading: `91234 56789`.
  ///
  /// Display only - the backend stored the bare 10 digits and expects them
  /// back that way.
  String get formattedPhone {
    if (contactPhone.length != 10) {
      return contactPhone;
    }
    return '${contactPhone.substring(0, 5)} ${contactPhone.substring(5)}';
  }

  static int? _asInt(dynamic value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return null;
  }

  static String? _asText(dynamic value) {
    if (value is! String) {
      return null;
    }
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
