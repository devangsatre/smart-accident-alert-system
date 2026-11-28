import 'accident_severity.dart';
import 'false_positive_assessment.dart';
import 'impact_sample.dart';
import 'location_sample.dart';
import 'rotation_sample.dart';

/// One impact the detector accepted, with everything needed to describe it.
///
/// This is the detection layer's output and its **end**. Nothing here sends an
/// emergency alert, and the layer that builds it has no HTTP client to send one
/// with - deliberately. The confirmation flow ("Are you OK?", the countdown,
/// the escalation to SMS and an ambulance call) belongs to the phase that
/// reports the accident, and the backend owns the decision. A detection layer
/// able to dial an ambulance by itself would be one bug away from dialling it
/// for a dropped phone, and ANALYSIS.md finding F1 shows the report path
/// already dispatches alerts before it reports success - so that path needs an
/// idempotency key before any client is allowed to trigger it.
///
/// The signals a report will eventually carry are gathered here, in the
/// backend's own vocabulary (`AccidentReportRequest` and the false-positive
/// columns on `Accident`): the raw triples, the magnitude, the severity, the
/// free-fall flag, and the two GPS speeds.
class DetectedImpact {
  const DetectedImpact({
    required this.accelerometer,
    required this.impactMagnitudeG,
    required this.severity,
    required this.freeFallDetected,
    required this.detectedAt,
    this.gyroscope,
    this.location,
    this.preImpactSpeedKmh,
    this.postImpactSpeedKmh,
  });

  /// The accelerometer reading that was accepted as the impact.
  final ImpactSample accelerometer;

  /// The impact magnitude in G-force, as `Accident.impactMagnitude` expects.
  ///
  /// Stored rather than recomputed from [accelerometer] so the value shown to
  /// the driver is exactly the one a report would send.
  final double impactMagnitudeG;

  /// The severity band for [impactMagnitudeG].
  final AccidentSeverity severity;

  /// Whether a sustained free-fall immediately preceded this impact.
  ///
  /// `AccidentReportRequest.freeFallDetected`.
  final bool freeFallDetected;

  /// When the impact was accepted.
  final DateTime detectedAt;

  /// The most recent gyroscope reading at the moment of impact, when one had
  /// arrived.
  ///
  /// Nullable because the two sensors are separate streams: on a device with no
  /// gyroscope, or before its first event, there is nothing to report.
  final RotationSample? gyroscope;

  /// The GPS fix in force when the impact was detected, when there was one.
  final LocationSample? location;

  /// Ground speed just before the impact, in km/h, or null when unknown.
  ///
  /// Null is a real outcome - no location permission, or no fix yet - and it
  /// must stay distinct from zero, because zero is the *stationary* reading
  /// that the false-positive scorer treats as suspicious.
  final double? preImpactSpeedKmh;

  /// Ground speed a few seconds after the impact, in km/h, or null.
  ///
  /// Null until the post-impact fix arrives; see [withPostImpactSpeed].
  final double? postImpactSpeedKmh;

  /// The false-accident verdict for these signals.
  ///
  /// Derived rather than stored, so it cannot go stale: the post-impact speed
  /// arrives after the impact does, and the score has to change with it. Every
  /// reader therefore sees an assessment consistent with the fields above it.
  FalsePositiveAssessment get falsePositive => FalsePositiveAssessment.evaluate(
    freeFallDetected: freeFallDetected,
    preImpactSpeedKmh: preImpactSpeedKmh,
    postImpactSpeedKmh: postImpactSpeedKmh,
  );

  /// Whether a GPS fix was attached, so a screen can say the position is known.
  bool get hasLocation => location != null;

  /// Whether a speed comparison was possible at all.
  ///
  /// False means the speed signals could not fire - which the screen must not
  /// present as "the crash looked genuine", because with no GPS the checks
  /// simply did not run.
  bool get hasSpeedContext =>
      preImpactSpeedKmh != null && postImpactSpeedKmh != null;

  /// The magnitude at two decimals, for a readout.
  String get formattedMagnitudeG => '${impactMagnitudeG.toStringAsFixed(2)} G';

  /// Returns a copy carrying the GPS context known at detection time.
  ///
  /// Called once, immediately after the detector accepts an impact, to attach
  /// what the location service already knows. [hasLocation] and the speed can
  /// each still be null, because a missing GPS fix is normal rather than an
  /// error.
  DetectedImpact withLocationContext({
    required LocationSample? location,
    required double? preImpactSpeedKmh,
  }) {
    return DetectedImpact(
      accelerometer: accelerometer,
      impactMagnitudeG: impactMagnitudeG,
      severity: severity,
      freeFallDetected: freeFallDetected,
      detectedAt: detectedAt,
      gyroscope: gyroscope,
      location: location,
      preImpactSpeedKmh: preImpactSpeedKmh,
      postImpactSpeedKmh: postImpactSpeedKmh,
    );
  }

  /// Returns a copy carrying the speed measured after the impact.
  ///
  /// The second and final enrichment. [postImpactSpeedKmh] may itself be null
  /// when the post-impact fix could not be taken, in which case the third
  /// false-positive signal simply never fires - which is the correct, honest
  /// outcome, and is what the backend does with a null speed too.
  DetectedImpact withPostImpactSpeed(double? postImpactSpeedKmh) {
    return DetectedImpact(
      accelerometer: accelerometer,
      impactMagnitudeG: impactMagnitudeG,
      severity: severity,
      freeFallDetected: freeFallDetected,
      detectedAt: detectedAt,
      gyroscope: gyroscope,
      location: location,
      preImpactSpeedKmh: preImpactSpeedKmh,
      postImpactSpeedKmh: postImpactSpeedKmh,
    );
  }

  @override
  String toString() =>
      'DetectedImpact(${severity.wireName}, $formattedMagnitudeG, '
      'freeFall: $freeFallDetected, at: $detectedAt)';
}
