import 'accident_severity.dart';
import 'accident_status.dart';

/// One row of the driver's accident history, as `AccidentController` returns it
/// from `GET /api/accident/history?driverId=`.
///
/// Mirrors one element of the `data` array of
/// `ApiResponse<List<AccidentResponse>>`:
///
/// ```json
/// {
///   "id": 42,
///   "driverId": 7,
///   "driverName": "Rahul Sharma",
///   "driverPhone": "9876543210",
///   "impactMagnitude": 9.5,
///   "severity": "MEDIUM",
///   "status": "CONFIRMING",
///   "confirmationAttempts": 0,
///   "maxConfirmationAttempts": 3,
///   "confirmationDeadline": null,
///   "driverResponded": false,
///   "latitude": 19.8762,
///   "longitude": 75.3433,
///   "locationAddress": "Jalna Road, Aurangabad",
///   "alertSent": false,
///   "alertSentAt": null,
///   "detectedAt": "2026-09-19T17:00:00",
///   "resolvedAt": null,
///   "notes": null,
///   "freeFallDetected": false,
///   "preImpactSpeedKmh": null,
///   "postImpactSpeedKmh": null,
///   "falsePositiveSuspected": false,
///   "falsePositiveScore": 0,
///   "falsePositiveReason": null
/// }
/// ```
///
/// ### Why this is not `RecordedAccident`
///
/// `RecordedAccident` is the *write path's* echo: it parses the accident the
/// backend has just created or answered about, and it deliberately refuses a
/// row whose status it cannot read, because guessing a status there would be
/// guessing whether an ambulance was called.
///
/// A history row answers a different question. It is a past event being listed
/// for the driver to browse, and one row whose severity word a future backend
/// renamed must not blank the whole list or hide the rows around it. So
/// everything optional here is genuinely optional, and the UI shows only what
/// arrived - it never fills a gap with a default.
///
/// The one non-negotiable field is [id]: it is the row's identity, and a list
/// of rows that cannot be told apart is worse than no list.
class AccidentHistoryEntry {
  const AccidentHistoryEntry({
    required this.id,
    this.driverId,
    this.severity,
    this.status,
    this.impactMagnitudeG,
    this.detectedAt,
    this.resolvedAt,
    this.alertSentAt,
    this.latitude,
    this.longitude,
    this.locationAddress,
    this.alertSent = false,
    this.driverResponded = false,
    this.confirmationAttempts,
    this.maxConfirmationAttempts,
    this.freeFallDetected,
    this.preImpactSpeedKmh,
    this.postImpactSpeedKmh,
    this.falsePositiveSuspected = false,
    this.falsePositiveScore,
    this.falsePositiveReason,
    this.notes,
  });

  /// Parses one element of the history list.
  ///
  /// Returns null only when the element carries no usable [id]. Every other
  /// field, including `severity` and `status`, is read leniently: an unknown
  /// word becomes null and the UI omits that line rather than inventing one.
  static AccidentHistoryEntry? fromJson(Map<String, dynamic> json) {
    final int? id = _asInt(json['id']);

    if (id == null) {
      return null;
    }

    return AccidentHistoryEntry(
      id: id,
      driverId: _asInt(json['driverId']),
      severity: AccidentSeverity.fromWireName(json['severity']),
      status: AccidentStatus.fromWireName(json['status']),
      impactMagnitudeG: _asDouble(json['impactMagnitude']),
      detectedAt: _asDateTime(json['detectedAt']),
      resolvedAt: _asDateTime(json['resolvedAt']),
      alertSentAt: _asDateTime(json['alertSentAt']),
      latitude: _asDouble(json['latitude']),
      longitude: _asDouble(json['longitude']),
      locationAddress: _asText(json['locationAddress']),
      alertSent: json['alertSent'] == true,
      driverResponded: json['driverResponded'] == true,
      confirmationAttempts: _asInt(json['confirmationAttempts']),
      maxConfirmationAttempts: _asInt(json['maxConfirmationAttempts']),
      freeFallDetected: _asBool(json['freeFallDetected']),
      preImpactSpeedKmh: _asDouble(json['preImpactSpeedKmh']),
      postImpactSpeedKmh: _asDouble(json['postImpactSpeedKmh']),
      falsePositiveSuspected: json['falsePositiveSuspected'] == true,
      falsePositiveScore: _asInt(json['falsePositiveScore']),
      falsePositiveReason: _asText(json['falsePositiveReason']),
      notes: _asText(json['notes']),
    );
  }

  /// Primary key. The row's identity and the key of the detail route.
  final int id;

  /// The driver the row belongs to, when the backend stated it.
  ///
  /// Shown only as a cross-check; the list is already scoped server-side, so
  /// the UI never filters on it.
  final int? driverId;

  /// The band the backend classified the impact into, when it said.
  final AccidentSeverity? severity;

  /// How far the backend took the accident, when the word is one this app
  /// knows.
  final AccidentStatus? status;

  /// The impact in G-force, when the backend stored one.
  final double? impactMagnitudeG;

  /// When the backend recorded the accident.
  ///
  /// Null is possible in a malformed response and is rendered as "not
  /// recorded" rather than as the current time.
  final DateTime? detectedAt;

  /// When the accident was resolved, when it has been.
  final DateTime? resolvedAt;

  /// When the emergency alert went out, when it did.
  final DateTime? alertSentAt;

  /// Where it happened, when the app had a fix at the time.
  final double? latitude;
  final double? longitude;

  /// Human-readable place, when the backend had one.
  final String? locationAddress;

  /// Whether the backend recorded the full emergency alert as sent.
  final bool alertSent;

  /// Whether the driver answered the "Are you OK?" prompt at all.
  final bool driverResponded;

  /// How many prompts the backend recorded.
  final int? confirmationAttempts;

  /// How many prompts this accident allowed.
  final int? maxConfirmationAttempts;

  /// The free-fall signal as stored, when the client reported one.
  final bool? freeFallDetected;

  /// Vehicle speed before the impact, km/h, when it was reported.
  final double? preImpactSpeedKmh;

  /// Vehicle speed after the impact, km/h, when it was reported.
  final double? postImpactSpeedKmh;

  /// Whether the backend's scorer suspected a dropped or thrown phone.
  final bool falsePositiveSuspected;

  /// The suspicion score, when the backend computed one.
  final int? falsePositiveScore;

  /// The backend's reason summary, when it suspected a false positive.
  final String? falsePositiveReason;

  /// The backend's own note about how the accident was resolved.
  final String? notes;

  /// Whether both coordinates are present, so a map can be drawn.
  ///
  /// The single check the UI uses before offering a map: a latitude without a
  /// longitude is not a position, and plotting one against a zero would put
  /// the marker in the Gulf of Guinea.
  bool get hasCoordinates => latitude != null && longitude != null;

  /// The magnitude at two decimals with its unit, when known.
  String? get formattedMagnitudeG => impactMagnitudeG == null
      ? null
      : '${impactMagnitudeG!.toStringAsFixed(2)} G';

  /// `19.876200, 75.343300`, or null when either half is missing.
  ///
  /// Six decimals is roughly 11 cm - the precision someone passing a
  /// coordinate to a dispatcher over the phone expects; fewer would round
  /// away the street.
  String? get formattedCoordinates {
    final double? lat = latitude;
    final double? lng = longitude;

    if (lat == null || lng == null) {
      return null;
    }

    return '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}';
  }

  static int? _asInt(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return null;
  }

  static double? _asDouble(Object? value) {
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value.trim());
    }
    return null;
  }

  static bool? _asBool(Object? value) {
    return value is bool ? value : null;
  }

  /// Parses the backend's naive `LocalDateTime` strings.
  ///
  /// `AccidentResponse.detectedAt` is a `LocalDateTime`, so Jackson writes it
  /// with no zone (`2026-09-19T17:00:00`). [DateTime.tryParse] reads that as
  /// local time, which is what the backend means - it stores the server's wall
  /// clock. The UI formats it as-is and never converts, so the time shown
  /// matches the time the server recorded.
  static DateTime? _asDateTime(Object? value) {
    if (value is! String) {
      return null;
    }
    return DateTime.tryParse(value.trim());
  }

  static String? _asText(Object? value) {
    if (value is! String) {
      return null;
    }
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
