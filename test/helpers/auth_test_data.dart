import 'dart:convert';

import 'package:accident_alert_app/models/auth_session.dart';

/// Shared fixtures for the Phase 2 tests.
///
/// The bodies here are copied from what the backend actually returns - the
/// `ApiResponse` envelope from
/// `com.accident.alert.dto.ApiResponse`, an `AuthResponse` from a successful
/// login, and a `Driver` record from a successful registration.

/// A device id shaped like the UUID v4 the app generates.
const String testDeviceId = '11111111-2222-4333-8444-555555555555';

/// Email used by the fixtures.
const String testEmail = 'rahul@gmail.com';

/// Driver id used by the fixtures.
const int testDriverId = 7;

/// Builds a syntactically valid JWT whose payload carries an `exp` claim.
///
/// The signature is not real - nothing in the app verifies it, and the sample
/// backend secret must never appear in this repository. That is the point:
/// [readJwtExpiry] only decodes the payload, and a real token would prove no
/// more than this one does.
String sampleJwt({
  Duration expiresIn = const Duration(hours: 24),
  bool pad = true,
  String email = testEmail,
  int driverId = testDriverId,
}) {
  final int expSeconds =
      DateTime.now().toUtc().add(expiresIn).millisecondsSinceEpoch ~/ 1000;

  String encode(Map<String, dynamic> value) {
    final String encoded = base64Url.encode(utf8.encode(jsonEncode(value)));
    return pad ? encoded : encoded.replaceAll('=', '');
  }

  final String header = encode(<String, dynamic>{'alg': 'HS512', 'typ': 'JWT'});
  final String payload = encode(<String, dynamic>{
    'sub': email,
    'driverId': driverId,
    'exp': expSeconds,
  });

  return '$header.$payload.c2lnbmF0dXJl';
}

/// A session as it would come back from `POST /api/auth/login`.
AuthSession sampleSession({
  String? token,
  Duration expiresIn = const Duration(hours: 24),
  String name = 'Rahul Sharma',
}) {
  final String jwt = token ?? sampleJwt(expiresIn: expiresIn);
  return AuthSession.fromLoginData(<String, dynamic>{
    'token': jwt,
    'tokenType': 'Bearer',
    'driverId': testDriverId,
    'name': name,
    'email': testEmail,
  });
}

/// The full `ApiResponse<AuthResponse>` body from a successful login.
String loginSuccessBody({String? token, String name = 'Rahul Sharma'}) {
  return jsonEncode(<String, dynamic>{
    'success': true,
    'message': 'Login successful',
    'data': <String, dynamic>{
      'token': token ?? sampleJwt(),
      'tokenType': 'Bearer',
      'driverId': testDriverId,
      'name': name,
      'email': testEmail,
    },
    'timestamp': '2026-09-19T17:00:00',
  });
}

/// The full `ApiResponse<Driver>` body from a successful registration.
String registerSuccessBody() {
  return jsonEncode(<String, dynamic>{
    'success': true,
    'message': 'Driver registered successfully',
    'data': <String, dynamic>{
      'id': testDriverId,
      'name': 'Rahul Sharma',
      'email': testEmail,
      'phone': '9876543210',
      'deviceId': testDeviceId,
      'vehicleNumber': 'MH-12-AB-1234',
      'bloodGroup': 'B+',
      'isActive': true,
      'registeredAt': '2026-09-19T17:00:00',
    },
    'timestamp': '2026-09-19T17:00:00',
  });
}

/// An `ApiResponse` error envelope, exactly as `GlobalExceptionHandler` builds
/// it.
String errorBody(String message) {
  return jsonEncode(<String, dynamic>{
    'success': false,
    'message': message,
    'data': null,
    'timestamp': '2026-09-19T17:00:00',
  });
}

/// One `EmergencyContactResponse` as the backend serialises it.
Map<String, dynamic> emergencyContactJson({
  int id = 3,
  int driverId = testDriverId,
  String contactName = 'Priya Sharma',
  String contactPhone = '9123456789',
  String? contactEmail = 'priya@gmail.com',
  String? relationship = 'wife',
  int priority = 1,
  bool isActive = true,
}) {
  return <String, dynamic>{
    'id': id,
    'driverId': driverId,
    'contactName': contactName,
    'contactPhone': contactPhone,
    'contactEmail': contactEmail,
    'relationship': relationship,
    'priority': priority,
    'isActive': isActive,
    'addedAt': '2026-09-19T17:00:00',
  };
}

/// The full `ApiResponse<List<EmergencyContactResponse>>` body from
/// `GET /api/contact/driver/{driverId}`.
String emergencyContactListBody({List<Map<String, dynamic>>? contacts}) {
  final List<Map<String, dynamic>> rows = contacts ?? <Map<String, dynamic>>[];

  return jsonEncode(<String, dynamic>{
    'success': true,
    'message': 'Found ${rows.length} contact(s)',
    'data': rows,
    'timestamp': '2026-09-19T17:00:00',
  });
}

/// The full `ApiResponse<EmergencyContactResponse>` body from
/// `POST /api/contact/add`.
String emergencyContactAddedBody({Map<String, dynamic>? contact}) {
  return jsonEncode(<String, dynamic>{
    'success': true,
    'message': 'Emergency contact added successfully',
    'data': contact ?? emergencyContactJson(),
    'timestamp': '2026-09-19T17:00:00',
  });
}

/// The full `ApiResponse<Void>` body from `DELETE /api/contact/{id}`.
String emergencyContactDeletedBody() {
  return jsonEncode(<String, dynamic>{
    'success': true,
    'message': 'Contact deleted successfully',
    'data': null,
    'timestamp': '2026-09-19T17:00:00',
  });
}
