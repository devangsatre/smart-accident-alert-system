/// The driver record the backend returns from `POST /api/driver/register`.
///
/// Only the fields the app actually uses are mapped. The backend also sends
/// `accidents` and `emergencyContacts`, but they belong to later phases; the
/// password hash is never sent at all (`@JsonIgnore` on the entity).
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
  });

  /// Builds a profile from the `data` object of a register response.
  ///
  /// Throws [FormatException] when the required identity fields are missing -
  /// a profile without an id or email is not something the app can use.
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
      vehicleNumber: json['vehicleNumber'] as String?,
      bloodGroup: json['bloodGroup'] as String?,
      isActive: json['isActive'] as bool? ?? true,
    );
  }

  /// Backend primary key.
  final int id;

  /// Full name.
  final String name;

  /// Login email, unique on the backend.
  final String email;

  /// 10-digit phone number.
  final String phone;

  /// Device id the driver registered with. Must match this installation's
  /// stored device id for the backend to treat it as the same device.
  final String deviceId;

  /// Optional vehicle registration number.
  final String? vehicleNumber;

  /// Optional blood group, shown to responders once alerts exist.
  final String? bloodGroup;

  /// False when the account has been deactivated on the backend.
  final bool isActive;
}
