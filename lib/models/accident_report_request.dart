import 'detected_impact.dart';
import 'location_sample.dart';

/// The body sent to `POST /api/accident/report`.
///
/// Mirrors `com.accident.alert.dto.AccidentReportRequest` field for field:
///
/// ```json
/// {
///   "driverId": 7,
///   "accelerometerX": 2.5,
///   "accelerometerY": -18.3,
///   "accelerometerZ": 9.8,
///   "gyroscopeX": 0.3,
///   "gyroscopeY": -1.2,
///   "gyroscopeZ": 0.1,
///   "impactMagnitude": 18.6,
///   "latitude": 19.8762,
///   "longitude": 75.3433,
///   "locationAddress": "Jalna Road, Aurangabad, MH",
///   "freeFallDetected": true,
///   "preImpactSpeedKmh": 42.0,
///   "postImpactSpeedKmh": 3.5
/// }
/// ```
///
/// The raw accelerometer triples are carried in metres per second squared and
/// [impactMagnitudeG] is carried **in G**, which is not the unit the backend's
/// own example comment implies. That is deliberate and it is the unit the
/// endpoint actually compares against:
/// `AccidentSeverityService.calculateSeverity` treats the value it is handed as
/// G-force, while `computeImpactMagnitude` - its recompute-from-raw fallback -
/// divides m/s² by 9.81 first. Sending m/s² as the magnitude makes a phone
/// resting on a seat look like a medium-severity crash (ANALYSIS.md finding
/// F6), so this class never does. [impactMagnitudeG] is the number the
/// detection layer already classified against, and the backend re-classifies
/// from it to the same band.
class AccidentReportRequest {
  const AccidentReportRequest({
    required this.driverId,
    required this.accelerometerX,
    required this.accelerometerY,
    required this.accelerometerZ,
    required this.impactMagnitudeG,
    required this.latitude,
    required this.longitude,
    this.clientRequestId,
    this.gyroscopeX,
    this.gyroscopeY,
    this.gyroscopeZ,
    this.locationAddress,
    this.freeFallDetected,
    this.preImpactSpeedKmh,
    this.postImpactSpeedKmh,
  });

  /// Builds the body for [impact] on behalf of [driverId], or null when the
  /// impact cannot be reported.
  ///
  /// Null means the impact carried no GPS fix, and that is a hard stop rather
  /// than a nicety: `AccidentReportRequest.latitude` and `.longitude` are both
  /// `@NotNull` on the backend, so a report without coordinates is rejected
  /// with a 400 before anything is recorded. There is no "unknown location"
  /// encoding to fall back on, and inventing 0,0 would point an ambulance at
  /// the Gulf of Guinea. The caller must say the position is unknown and refuse
  /// to report, which is what `AccidentAlertController` does.
  ///
  /// [driverId] comes from the stored session, so this can only ever file an
  /// accident against the signed-in driver.
  static AccidentReportRequest? fromImpact({
    required int driverId,
    required DetectedImpact impact,
  }) {
    final LocationSample? location = impact.location;

    if (location == null) {
      return null;
    }

    return AccidentReportRequest(
      driverId: driverId,
      clientRequestId: idempotencyKeyFor(driverId: driverId, impact: impact),
      accelerometerX: impact.accelerometer.x,
      accelerometerY: impact.accelerometer.y,
      accelerometerZ: impact.accelerometer.z,
      gyroscopeX: impact.gyroscope?.x,
      gyroscopeY: impact.gyroscope?.y,
      gyroscopeZ: impact.gyroscope?.z,
      impactMagnitudeG: impact.impactMagnitudeG,
      latitude: location.latitude,
      longitude: location.longitude,
      freeFallDetected: impact.freeFallDetected,
      preImpactSpeedKmh: impact.preImpactSpeedKmh,
      postImpactSpeedKmh: impact.postImpactSpeedKmh,
    );
  }

  /// The idempotency key for one accident, stable across repeats.
  ///
  /// `AccidentService.reportAccident` looks this up before doing anything else,
  /// so a repeated report carrying the same key returns the accident already
  /// filed for it instead of creating a second row and placing a second
  /// ambulance call. Derived from the driver and the moment of detection, both
  /// of which are fixed for one crash - and the detector's cooldown means two
  /// distinct impacts can never share a `detectedAt`. Deterministic rather than
  /// random, so rebuilding the request reproduces the same key.
  static String idempotencyKeyFor({
    required int driverId,
    required DetectedImpact impact,
  }) => 'driver-$driverId-impact-${impact.detectedAt.microsecondsSinceEpoch}';

  /// Primary key of the driver the accident belongs to.
  final int driverId;

  /// The backend's idempotency key for this report, when one was supplied.
  ///
  /// Sent as `clientRequestId`. A repeat of the same key is treated by the
  /// backend as the same accident and answered with the row it already stored,
  /// so this is what makes a repeated report safe rather than a second accident
  /// row and a second ambulance call.
  final String? clientRequestId;

  /// Impact magnitude in G-force, the unit severity is classified from.
  final double impactMagnitudeG;

  /// Acceleration on each axis in m/s², gravity included.
  final double accelerometerX;
  final double accelerometerY;
  final double accelerometerZ;

  /// Rotation rate on each axis in rad/s, when a gyroscope reading was held.
  final double? gyroscopeX;
  final double? gyroscopeY;
  final double? gyroscopeZ;

  /// Where the impact happened. Required by the backend.
  final double latitude;
  final double longitude;

  /// Human-readable place, when one is known.
  ///
  /// The app has no reverse geocoder, so this is normally null and the backend
  /// stores null. The field is carried so a reading that does arrive is not
  /// dropped.
  final String? locationAddress;

  /// Whether a free-fall preceded the impact: the first false-positive signal.
  final bool? freeFallDetected;

  /// GPS speed just before the impact, in km/h, when one was known.
  final double? preImpactSpeedKmh;

  /// GPS speed shortly after the impact, in km/h, when one was known.
  final double? postImpactSpeedKmh;

  /// The JSON body for the report endpoint.
  ///
  /// Optional fields are omitted when unknown rather than sent as null, which
  /// is how the backend distinguishes "no signal" from a real zero: its
  /// `evaluateFalsePositive` skips a null speed and would score a present zero
  /// as a stationary vehicle.
  ///
  /// `freeFallDetected` is the one flag always sent, defaulting to false: the
  /// backend reads it with `Boolean.TRUE.equals`, so an absent flag and a false
  /// one mean the same thing, and sending it makes the body explicit.
  Map<String, dynamic> toJson() {
    final Map<String, dynamic> body = <String, dynamic>{
      'driverId': driverId,
      'accelerometerX': accelerometerX,
      'accelerometerY': accelerometerY,
      'accelerometerZ': accelerometerZ,
      'impactMagnitude': impactMagnitudeG,
      'latitude': latitude,
      'longitude': longitude,
      'freeFallDetected': freeFallDetected ?? false,
    };

    _putIfPresent(body, 'gyroscopeX', gyroscopeX);
    _putIfPresent(body, 'gyroscopeY', gyroscopeY);
    _putIfPresent(body, 'gyroscopeZ', gyroscopeZ);
    _putIfPresent(body, 'preImpactSpeedKmh', preImpactSpeedKmh);
    _putIfPresent(body, 'postImpactSpeedKmh', postImpactSpeedKmh);

    final String? address = _trimmedOrNull(locationAddress);
    if (address != null) {
      body['locationAddress'] = address;
    }

    final String? requestId = _trimmedOrNull(clientRequestId);
    if (requestId != null) {
      body['clientRequestId'] = requestId;
    }

    return body;
  }

  static void _putIfPresent(
    Map<String, dynamic> body,
    String key,
    Object? value,
  ) {
    if (value != null) {
      body[key] = value;
    }
  }

  static String? _trimmedOrNull(String? value) {
    final String? trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
