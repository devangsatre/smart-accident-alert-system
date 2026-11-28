/// The body sent to `POST /api/driver/register`.
///
/// Mirrors `com.accident.alert.dto.DriverRegisterRequest` exactly, including
/// the validation the backend enforces, so client-side checks and server-side
/// checks agree:
///
/// * `name`, `email`, `password`, `phone`, `deviceId` are required
/// * `password` must be at least 6 characters
/// * `phone` must be exactly 10 digits
/// * `vehicleNumber` and `bloodGroup` are optional and simply omitted when
///   blank, rather than sent as empty strings.
class RegistrationDetails {
  const RegistrationDetails({
    required this.name,
    required this.email,
    required this.password,
    required this.phone,
    required this.deviceId,
    this.vehicleNumber,
    this.bloodGroup,
  });

  /// Driver's full name.
  final String name;

  /// Login email. Unique on the backend, and the JWT subject.
  final String email;

  /// Plain-text password for this request only. The backend BCrypt-hashes it
  /// before storing; it is never persisted on the device.
  final String password;

  /// 10-digit Indian mobile number.
  final String phone;

  /// This installation's stored device id, so the backend can bind the
  /// account to the phone that registered it.
  final String deviceId;

  /// Optional vehicle registration number.
  final String? vehicleNumber;

  /// Optional blood group.
  final String? bloodGroup;

  /// The JSON body for the register endpoint.
  ///
  /// Optional fields are dropped when blank so the backend stores null rather
  /// than an empty string.
  Map<String, dynamic> toJson() {
    final Map<String, dynamic> body = <String, dynamic>{
      'name': name,
      'email': email,
      'password': password,
      'phone': phone,
      'deviceId': deviceId,
    };

    final String? vehicle = _trimmedOrNull(vehicleNumber);
    if (vehicle != null) {
      body['vehicleNumber'] = vehicle;
    }

    final String? blood = _trimmedOrNull(bloodGroup);
    if (blood != null) {
      body['bloodGroup'] = blood;
    }

    return body;
  }

  static String? _trimmedOrNull(String? value) {
    final String? trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
