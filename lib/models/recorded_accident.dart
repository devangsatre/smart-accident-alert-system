import 'accident_severity.dart';
import 'accident_status.dart';

/// One accident as the backend reports it back, after a report or a response.
///
/// Both `POST /api/accident/report` and `POST /api/accident/respond` answer
/// with the `Accident` entity inside the usual envelope, so this is the one
/// shape both paths read. Only the fields the app can act on are parsed: the
/// identity ([id]) it needs to answer with, and the [status] and [severity]
/// that say what the backend decided.
///
/// The entity's `driver` association is deliberately not required. It is a lazy
/// `@ManyToOne`, and ANALYSIS.md finding F1 records why the app must not depend
/// on it: with `spring.jpa.open-in-view=false` and the session closed, Jackson
/// cannot serialise that association, and the report endpoint answers 500
/// *after* the accident row is committed and after the emergency alert has gone
/// out. That finding is the reason a 500 is not read as a failure anywhere in
/// this phase - see `AccidentAlertResult`.
class RecordedAccident {
  const RecordedAccident({
    required this.id,
    required this.status,
    this.severity,
    this.driverId,
    this.impactMagnitudeG,
    this.confirmationAttempts = 0,
    this.maxConfirmationAttempts,
    this.driverResponded = false,
    this.alertSent = false,
    this.detectedAt,
    this.resolvedAt,
    this.notes,
    this.falsePositiveSuspected = false,
    this.falsePositiveScore = 0,
    this.falsePositiveReason,
    this.freeFallDetected,
    this.preImpactSpeedKmh,
    this.postImpactSpeedKmh,
    this.latitude,
    this.longitude,
    this.locationAddress,
  });

  /// Builds the record from the `data` object of a report or respond response.
  ///
  /// Returns null when the object cannot be understood - no id, or a status
  /// word this app does not know. Both are refusals rather than defaults: an id
  /// is required to answer the backend at all, and a status is the only honest
  /// source of whether an ambulance was called, so guessing either would be
  /// inventing the outcome of an emergency. The caller turns null into an
  /// unreadable-response failure, which is the same outcome as any other
  /// unparseable 2xx.
  static RecordedAccident? fromJson(Map<String, dynamic> json) {
    final int? id = _asInt(json['id']);
    final AccidentStatus? status = AccidentStatus.fromWireName(json['status']);

    if (id == null || status == null) {
      return null;
    }

    return RecordedAccident(
      id: id,
      status: status,
      severity: AccidentSeverity.fromWireName(json['severity']),
      // Flat first (what `AccidentResponse` sends now), then the nested form
      // the entity used to produce. Reading both costs nothing and keeps this
      // model working against either backend.
      driverId:
          _asInt(json['driverId']) ?? _asInt(_nested(json['driver'], 'id')),
      impactMagnitudeG: _asDouble(json['impactMagnitude']),
      confirmationAttempts: _asInt(json['confirmationAttempts']) ?? 0,
      maxConfirmationAttempts: _asInt(json['maxConfirmationAttempts']),
      driverResponded: json['driverResponded'] == true,
      alertSent: json['alertSent'] == true,
      detectedAt: _asDateTime(json['detectedAt']),
      resolvedAt: _asDateTime(json['resolvedAt']),
      notes: _asText(json['notes']),
      falsePositiveSuspected: json['falsePositiveSuspected'] == true,
      falsePositiveScore: _asInt(json['falsePositiveScore']) ?? 0,
      falsePositiveReason: _asText(json['falsePositiveReason']),
      freeFallDetected: _asBool(json['freeFallDetected']),
      preImpactSpeedKmh: _asDouble(json['preImpactSpeedKmh']),
      postImpactSpeedKmh: _asDouble(json['postImpactSpeedKmh']),
      latitude: _asDouble(json['latitude']),
      longitude: _asDouble(json['longitude']),
      locationAddress: _asText(json['locationAddress']),
    );
  }

  /// Primary key of the accident, needed to answer "Are you OK?" for it.
  final int id;

  /// What the backend has done with it so far.
  ///
  /// The one field an emergency outcome is read from.
  /// [AccidentStatus.alertSent] means the alert really went out.
  final AccidentStatus status;

  /// The band the backend re-classified the impact into, when it said.
  ///
  /// The backend recomputes severity from the magnitude it was sent, so this is
  /// its answer rather than the app's local classification - and its answer is
  /// the one that decides the confirmation window.
  final AccidentSeverity? severity;

  /// The driver the accident belongs to, when the backend included one.
  final int? driverId;

  /// The magnitude the backend classified, in G-force, when it said.
  final double? impactMagnitudeG;

  /// How many "Are you OK?" prompts the backend has recorded.
  final int confirmationAttempts;

  /// How many the backend allows for this accident.
  ///
  /// Per-accident rather than global: `AccidentService` reduces it to 1 for a
  /// HIGH-severity event that looks like a dropped phone, so the app must read
  /// it rather than assume `AppConfig.confirmationAttempts`.
  final int? maxConfirmationAttempts;

  /// Whether the driver has answered at all.
  final bool driverResponded;

  /// Whether the backend recorded the full alert as sent.
  final bool alertSent;

  /// When the backend recorded the accident.
  final DateTime? detectedAt;

  /// When it was resolved, when it has been.
  final DateTime? resolvedAt;

  /// The backend's own note about how it was resolved.
  final String? notes;

  /// Whether the backend's scorer suspected a false positive.
  final bool falsePositiveSuspected;

  /// The score the backend computed, which may differ from the app's local one
  /// because it scored the numbers it was sent.
  final int falsePositiveScore;

  /// The backend's reason summary, when it suspected one.
  final String? falsePositiveReason;

  /// The free-fall flag as the backend stored it.
  final bool? freeFallDetected;

  /// The pre-impact speed as stored, in km/h.
  final double? preImpactSpeedKmh;

  /// The post-impact speed as stored, in km/h.
  final double? postImpactSpeedKmh;

  /// Where the backend recorded the accident.
  final double? latitude;
  final double? longitude;

  /// Human-readable place, when the backend had one.
  final String? locationAddress;

  /// Whether the backend has confirmed the emergency alert is out.
  ///
  /// True when either the status says so or the stored `alertSent` flag is set,
  /// because `AccidentService.triggerFullEmergencyAlert` writes both and any
  /// endpoint that returns the row between those two writes could show only
  /// one. Both readings mean the same thing to the driver, so either is enough.
  bool get hasDispatchedAlert => status.hasDispatchedAlert || alertSent;

  /// Whether the backend is still waiting for the driver's answer.
  bool get awaitsDriverResponse => status.awaitsDriverResponse;

  /// The magnitude at two decimals with its unit, when known.
  String? get formattedMagnitudeG => impactMagnitudeG == null
      ? null
      : '${impactMagnitudeG!.toStringAsFixed(2)} G';

  static dynamic _nested(Object? value, String key) {
    if (value is Map<String, dynamic>) {
      return value[key];
    }
    return null;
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
