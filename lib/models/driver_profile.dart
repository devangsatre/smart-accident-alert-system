import 'driver_profile_update.dart';

/// The driver's own record, as `GET /api/driver/me` returns it.
///
/// Also what a registration response carries, minus `registeredAt` - the
/// Phase 2 register screen maps the same object. Only the fields the app uses
/// are modelled; the backend's `DriverProfileResponse` sends exactly these,
/// and never the password hash.
///
/// The four fields [DriverProfileUpdate] can change are the ones this class
/// exposes a `copyWith` for. `id`, `email`, `deviceId` and `isActive` are
/// read-only here for the same reason the backend has no setter for them:
/// they are identity, not profile detail.
class DriverProfile {
  const DriverProfile({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.deviceId,
    this.vehicleNumber,
    this.bloodGroup,
    this.isActive = true,
    this.registeredAt,
  });

  /// Builds a profile from the `data` object of a profile or register
  /// response.
  ///
  /// Throws [FormatException] when the required identity fields are missing -
  /// a profile without an id or email is not something the app can use, and
  /// rendering a half-empty card would hide that the response was wrong.
  factory DriverProfile.fromJson(Map<String, dynamic> json) {
    final dynamic id = json['id'];
    final dynamic email = json['email'];

    if (id is! int || email is! String || email.isEmpty) {
      throw const FormatException('Driver response was missing id or email');
    }

    return DriverProfile(
      id: id,
      name: json['name'] as String? ?? '',
      email: email,
      phone: json['phone'] as String? ?? '',
      deviceId: json['deviceId'] as String? ?? '',
      vehicleNumber: _blankToNull(json['vehicleNumber']),
      bloodGroup: _blankToNull(json['bloodGroup']),
      isActive: json['isActive'] as bool? ?? true,
      registeredAt: _parseDateTime(json['registeredAt']),
    );
  }

  /// Backend primary key. Read-only.
  final int id;

  /// Full name. Editable.
  final String name;

  /// Login email, unique on the backend. Read-only - it is the JWT subject.
  final String email;

  /// 10-digit phone number, unique on the backend. Editable.
  final String phone;

  /// Device the account registered with. Read-only.
  final String deviceId;

  /// Optional vehicle registration number. Editable. Null when unset.
  final String? vehicleNumber;

  /// Optional blood group. Editable. Null when unset.
  final String? bloodGroup;

  /// False when the account has been deactivated. Read-only.
  final bool isActive;

  /// When the account was created. Read-only. Null when the backend did not
  /// say - a registration response carries no such field.
  final DateTime? registeredAt;

  /// Whether there is a vehicle number to show rather than "not provided".
  bool get hasVehicleNumber => vehicleNumber != null;

  /// Whether there is a blood group to show rather than "not provided".
  bool get hasBloodGroup => bloodGroup != null;

  /// The editable fields in the shape `PUT /api/driver/me` expects.
  ///
  /// An unset optional field is sent as an empty string rather than dropped:
  /// the backend reads blank as "clear this", and a missing key would be
  /// indistinguishable from a client that never knew the field existed.
  DriverProfileUpdate toUpdate() {
    return DriverProfileUpdate(
      name: name,
      phone: phone,
      vehicleNumber: vehicleNumber ?? '',
      bloodGroup: bloodGroup ?? '',
    );
  }

  /// A copy with the given editable fields replaced.
  ///
  /// Used to fold a successful save back into the screen's state without a
  /// second round trip: the response already carries the stored record.
  DriverProfile copyWith({
    String? name,
    String? phone,
    String? vehicleNumber,
    String? bloodGroup,
  }) {
    return DriverProfile(
      id: id,
      name: name ?? this.name,
      email: email,
      phone: phone ?? this.phone,
      deviceId: deviceId,
      vehicleNumber: vehicleNumber ?? this.vehicleNumber,
      bloodGroup: bloodGroup ?? this.bloodGroup,
      isActive: isActive,
      registeredAt: registeredAt,
    );
  }

  /// Treats an empty or whitespace-only optional field as "not set".
  ///
  /// The backend stores `null` for a cleared field, but a response that
  /// carried `""` would otherwise render as an empty row instead of the
  /// "not provided" state it means.
  static String? _blankToNull(dynamic value) {
    if (value is! String) {
      return null;
    }
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// `registeredAt` is an ISO-8601 local date-time from the backend.
  ///
  /// A value the app cannot read becomes null rather than failing the whole
  /// profile: an unreadable timestamp is not a reason to refuse to show
  /// somebody their own name.
  static DateTime? _parseDateTime(dynamic value) {
    if (value is! String || value.isEmpty) {
      return null;
    }
    return DateTime.tryParse(value);
  }
}
