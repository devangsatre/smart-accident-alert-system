import 'dart:convert';

import 'auth_test_data.dart';

/// Shared fixtures for the Phase 5.4 profile tests.
///
/// The bodies here are copied from what the backend actually returns: the
/// `ApiResponse` envelope from `com.accident.alert.dto.ApiResponse` wrapping a
/// `DriverProfileResponse`. Field names match
/// `lib/models/driver_profile.dart`, and there is deliberately no `password`
/// key - `DriverProfileResponse` has no such field, so a fixture that carried
/// one would be testing a shape the server cannot send.

/// One `DriverProfileResponse` as the backend serialises it.
Map<String, dynamic> driverProfileJson({
  int id = testDriverId,
  String name = 'Rahul Sharma',
  String email = testEmail,
  String phone = '9876543210',
  String deviceId = testDeviceId,
  String? vehicleNumber = 'MH-12-AB-1234',
  String? bloodGroup = 'B+',
  bool isActive = true,
  String? registeredAt = '2026-09-19T17:00:00',
}) {
  return <String, dynamic>{
    'id': id,
    'name': name,
    'email': email,
    'phone': phone,
    'deviceId': deviceId,
    'vehicleNumber': vehicleNumber,
    'bloodGroup': bloodGroup,
    'isActive': isActive,
    'registeredAt': registeredAt,
  };
}

/// The full `ApiResponse<DriverProfileResponse>` body, as both
/// `GET /api/driver/me` and `PUT /api/driver/me` return it.
String driverProfileBody({
  Map<String, dynamic>? profile,
  String message = 'Profile found',
}) {
  return jsonEncode(<String, dynamic>{
    'success': true,
    'message': message,
    'data': profile ?? driverProfileJson(),
    'timestamp': '2026-09-19T17:00:00',
  });
}
