/// The body of `PUT /api/driver/me` - the fields a driver may change.
///
/// Mirrors `DriverProfileUpdateRequest` on the backend, which carries exactly
/// these four fields and no others. There is deliberately no `id`, `email`,
/// `password` or `deviceId` here:
///
/// * **id** is taken from the verified token, so sending one would be
///   meaningless at best.
/// * **email** is the JWT subject and the login identity; changing it needs a
///   re-authentication flow, not a profile form.
/// * **password** must require the current password, otherwise a stolen token
///   becomes a permanent account takeover.
/// * **deviceId** is the registration binding, and changing it would let one
///   handset claim another's identity.
///
/// <h2>Put semantics</h2>
///
/// This is a full replacement, not a patch: every field the driver wants to
/// keep has to be sent. The edit form pre-fills all of them from the current
/// profile, so in practice it always is. A blank [vehicleNumber] or
/// [bloodGroup] clears the stored value, which is how a driver removes a
/// detail they no longer want on record.
class DriverProfileUpdate {
  const DriverProfileUpdate({
    required this.name,
    required this.phone,
    this.vehicleNumber = '',
    this.bloodGroup = '',
  });

  /// Full name. Required - the alert messages address the driver by it.
  final String name;

  /// 10-digit mobile number. Required, unique across drivers, and the SMS
  /// delivery address for emergency alerts.
  final String phone;

  /// Optional vehicle registration number. Empty clears it.
  final String vehicleNumber;

  /// Optional blood group. Empty clears it.
  final String bloodGroup;

  /// The JSON body the backend reads.
  ///
  /// Optional fields are always present, as `""` when cleared. Dropping the
  /// key would be indistinguishable from a client that never knew the field,
  /// and the backend's `@Pattern` accepts `""` as "clear" rather than a
  /// validation failure.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'name': name.trim(),
      'phone': phone.trim(),
      'vehicleNumber': vehicleNumber.trim(),
      'bloodGroup': bloodGroup.trim(),
    };
  }
}
