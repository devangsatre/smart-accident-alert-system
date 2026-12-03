import 'dart:convert';

import 'package:accident_alert_app/models/accident_severity.dart';
import 'package:accident_alert_app/models/detected_impact.dart';
import 'package:accident_alert_app/models/impact_sample.dart';
import 'package:accident_alert_app/models/location_sample.dart';

import 'auth_test_data.dart';

/// Fixtures for the Phase 7 accident-reporting tests.
///
/// The bodies here are copied from what `AccidentController` and
/// `GlobalExceptionHandler` actually return, so a test asserts against the
/// backend's real shape rather than one invented for the test.

/// One `Accident` as Jackson serialises it, inside the `data` object.
///
/// [status] defaults to `CONFIRMING`, which is what the backend returns for a
/// LOW/MEDIUM impact it wants the driver to confirm.
Map<String, dynamic> accidentJson({
  int id = 42,
  int driverId = testDriverId,
  String severity = 'MEDIUM',
  String status = 'CONFIRMING',
  double impactMagnitude = 9.5,
  int confirmationAttempts = 0,
  int? maxConfirmationAttempts = 3,
  bool driverResponded = false,
  bool alertSent = false,
  bool falsePositiveSuspected = false,
  int falsePositiveScore = 0,
  String? falsePositiveReason,
  bool? freeFallDetected = false,
  double? preImpactSpeedKmh,
  double? postImpactSpeedKmh,
  double latitude = 19.8762,
  double longitude = 75.3433,
  String? locationAddress,
  bool includeDriver = true,
}) {
  final Map<String, dynamic> json = <String, dynamic>{
    'id': id,
    'accelerometerX': 0.0,
    'accelerometerY': 0.0,
    'accelerometerZ': impactMagnitude * ImpactSample.standardGravityMs2,
    'gyroscopeX': 0.3,
    'gyroscopeY': -1.2,
    'gyroscopeZ': 0.1,
    'impactMagnitude': impactMagnitude,
    'severity': severity,
    'status': status,
    'confirmationAttempts': confirmationAttempts,
    'maxConfirmationAttempts': maxConfirmationAttempts,
    'driverResponded': driverResponded,
    'latitude': latitude,
    'longitude': longitude,
    'locationAddress': locationAddress,
    'alertSent': alertSent,
    'alertSentAt': null,
    'detectedAt': '2026-09-19T17:00:00',
    'resolvedAt': null,
    'notes': null,
    'freeFallDetected': freeFallDetected,
    'preImpactSpeedKmh': preImpactSpeedKmh,
    'postImpactSpeedKmh': postImpactSpeedKmh,
    'falsePositiveSuspected': falsePositiveSuspected,
    'falsePositiveScore': falsePositiveScore,
    'falsePositiveReason': falsePositiveReason,
  };

  // The lazy `driver` association is what makes F1 a 500 in production, so
  // tests can drop it to model the row as Jackson would fail to serialise it.
  if (includeDriver) {
    json['driver'] = <String, dynamic>{'id': driverId, 'name': 'Rahul Sharma'};
  }

  return json;
}

/// The full `ApiResponse<Accident>` body from `POST /api/accident/report`.
String accidentReportBody({
  Map<String, dynamic>? accident,
  String message = 'Accident recorded.',
}) {
  return jsonEncode(<String, dynamic>{
    'success': true,
    'message': message,
    'data': accident ?? accidentJson(),
    'timestamp': '2026-09-19T17:00:00',
  });
}

/// Decodes one `ApiResponse` body into its raw map form.
///
/// The delivery-status tests build their input from
/// [accidentDeliveryStatusBody] rather than hand-written maps, so a change to
/// the backend's shape is a change in one place - and decoding the envelope
/// here is what lets a test feed `AccidentDeliveryStatus.fromJson` exactly what
/// `ApiClient` would hand it.
Map<String, dynamic> decodeEnvelope(String body) {
  return (jsonDecode(body) as Map).cast<String, dynamic>();
}

/// One `AlertDeliveryResponse` as `AccidentController` serialises it.
Map<String, dynamic> alertDeliveryJson({
  int id = 1,
  String channel = 'SMS',
  String recipient = '9123456789',
  String outcome = 'SENT',
  String? detail,
  String attemptedAt = '2026-09-19T17:00:05',
}) {
  return <String, dynamic>{
    'id': id,
    'channel': channel,
    'recipient': recipient,
    'outcome': outcome,
    'detail': detail,
    'attemptedAt': attemptedAt,
  };
}

/// The full `ApiResponse<AccidentDeliveryStatusResponse>` body from
/// `GET /api/accident/{id}/deliveries`.
///
/// Defaults to the shape the panel has to render most carefully: an accident
/// whose alert went out, with one attempt that failed and two that succeeded.
String accidentDeliveryStatusBody({
  int accidentId = 42,
  String accidentStatus = 'ALERT_SENT',
  bool alertSent = true,
  List<Map<String, dynamic>>? deliveries,
  int? sentCount,
  int? failedCount,
  int? skippedCount,
  String message = '3 delivery attempt(s) recorded',
}) {
  final List<Map<String, dynamic>> rows =
      deliveries ??
      <Map<String, dynamic>>[
        alertDeliveryJson(id: 1, recipient: '9123456789'),
        alertDeliveryJson(
          id: 2,
          channel: 'EMAIL',
          outcome: 'FAILED',
          recipient: 'priya@gmail.com',
          detail: 'The mail server refused the message.',
        ),
        alertDeliveryJson(
          id: 3,
          channel: 'AMBULANCE_CALL',
          recipient: '+919529470627',
        ),
      ];

  return jsonEncode(<String, dynamic>{
    'success': true,
    'message': message,
    'data': <String, dynamic>{
      'accidentId': accidentId,
      'accidentStatus': accidentStatus,
      'alertSent': alertSent,
      'alertSentAt': alertSent ? '2026-09-19T17:00:06' : null,
      'deliveries': rows,
      'sentCount':
          sentCount ?? rows.where((r) => r['outcome'] == 'SENT').length,
      'failedCount':
          failedCount ?? rows.where((r) => r['outcome'] == 'FAILED').length,
      'skippedCount':
          skippedCount ?? rows.where((r) => r['outcome'] == 'SKIPPED').length,
      'hasAttempts': rows.isNotEmpty,
    },
    'timestamp': '2026-09-19T17:00:07',
  });
}

/// One `AccidentResponse` as `GET /api/accident/history` serialises it.
///
/// Deliberately not the same shape as [accidentJson]: the history endpoint
/// returns `AccidentResponse`, which flattens the driver to `driverId` /
/// `driverName` / `driverPhone` and drops the raw sensor triples. A test that
/// fed [accidentJson] to `AccidentHistoryEntry.fromJson` would pass while the
/// real endpoint failed, so the two fixtures are kept apart.
///
/// Every field is a named argument carrying the backend's own default, so a
/// test states the one thing it is changing rather than restating the body.
Map<String, dynamic> accidentHistoryRowJson({
  int id = 42,
  int driverId = testDriverId,
  String driverName = 'Rahul Sharma',
  String driverPhone = '9876543210',
  double? impactMagnitude = 9.5,
  String? severity = 'MEDIUM',
  String? status = 'CONFIRMING',
  int? confirmationAttempts = 0,
  int? maxConfirmationAttempts = 3,
  String? confirmationDeadline,
  bool? driverResponded = false,
  double? latitude = 19.8762,
  double? longitude = 75.3433,
  String? locationAddress = 'Jalna Road, Aurangabad',
  bool? alertSent = false,
  String? alertSentAt,
  String? detectedAt = '2026-09-19T17:00:00',
  String? resolvedAt,
  String? notes,
  bool? freeFallDetected = false,
  double? preImpactSpeedKmh,
  double? postImpactSpeedKmh,
  bool? falsePositiveSuspected = false,
  int? falsePositiveScore = 0,
  String? falsePositiveReason,
}) {
  return <String, dynamic>{
    'id': id,
    'driverId': driverId,
    'driverName': driverName,
    'driverPhone': driverPhone,
    'impactMagnitude': impactMagnitude,
    'severity': severity,
    'status': status,
    'confirmationAttempts': confirmationAttempts,
    'maxConfirmationAttempts': maxConfirmationAttempts,
    'confirmationDeadline': confirmationDeadline,
    'driverResponded': driverResponded,
    'latitude': latitude,
    'longitude': longitude,
    'locationAddress': locationAddress,
    'alertSent': alertSent,
    'alertSentAt': alertSentAt,
    'detectedAt': detectedAt,
    'resolvedAt': resolvedAt,
    'notes': notes,
    'freeFallDetected': freeFallDetected,
    'preImpactSpeedKmh': preImpactSpeedKmh,
    'postImpactSpeedKmh': postImpactSpeedKmh,
    'falsePositiveSuspected': falsePositiveSuspected,
    'falsePositiveScore': falsePositiveScore,
    'falsePositiveReason': falsePositiveReason,
  };
}

/// The full `ApiResponse<List<AccidentResponse>>` body from
/// `GET /api/accident/history?driverId=`.
String accidentHistoryBody({
  List<Map<String, dynamic>>? accidents,
  int driverId = testDriverId,
  String? message,
}) {
  final List<Map<String, dynamic>> rows =
      accidents ?? <Map<String, dynamic>>[accidentHistoryRowJson()];

  return jsonEncode(<String, dynamic>{
    'success': true,
    'message':
        message ?? 'Found ${rows.length} accident(s) for driver $driverId',
    'data': rows,
    'timestamp': '2026-09-19T17:05:00',
  });
}

/// A `DetectedImpact` with everything a report needs.
///
/// [withLocation] defaults to true, because the endpoint requires coordinates;
/// pass false to model the impact that cannot be reported at all.
DetectedImpact sampleImpact({
  double magnitudeG = 9.5,
  bool freeFallDetected = false,
  bool withLocation = true,
  double? preImpactSpeedKmh,
  double? postImpactSpeedKmh,
}) {
  return DetectedImpact(
    accelerometer: ImpactSample(
      x: 0,
      y: 0,
      z: magnitudeG * ImpactSample.standardGravityMs2,
      capturedAt: DateTime(2026, 9, 19, 17, 0, 0),
    ),
    impactMagnitudeG: magnitudeG,
    severity: AccidentSeverity.classify(magnitudeG),
    freeFallDetected: freeFallDetected,
    detectedAt: DateTime(2026, 9, 19, 17, 0, 0),
    location: withLocation
        ? LocationSample(
            latitude: 19.8762,
            longitude: 75.3433,
            capturedAt: DateTime(2026, 9, 19, 17, 0, 0),
            speedKmh: preImpactSpeedKmh,
          )
        : null,
    preImpactSpeedKmh: preImpactSpeedKmh,
    postImpactSpeedKmh: postImpactSpeedKmh,
  );
}
