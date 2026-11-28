import 'dart:math' as math;

/// One accelerometer reading: the phone's acceleration on three axes.
///
/// The app's own shape rather than `sensors_plus`'s `AccelerometerEvent`, for
/// the same reason [LocationSample] is not `geolocator`'s `Position`: it keeps
/// the plugin behind one adapter in `lib/sensors/`, and it lets a test feed a
/// synthetic impact through the detector with no platform channel. That matters
/// more here than anywhere else in the app, because the alternative way to test
/// impact detection is to crash a car.
///
/// Units are the ones the backend documents for `AccidentReportRequest`:
/// metres per second squared, **gravity included** - a phone sitting still on a
/// seat reads about 9.81 m/s² on one axis. [magnitudeG] converts to the G-force
/// the severity thresholds are expressed in, and does the division here once so
/// no caller can forget the factor of 9.81. ANALYSIS.md finding F6 records what
/// that confusion costs in the backend: a client sending m/s² into a G-force
/// comparison makes a stationary phone look like a medium-severity crash.
class ImpactSample {
  const ImpactSample({
    required this.x,
    required this.y,
    required this.z,
    required this.capturedAt,
  });

  /// Acceleration along the x axis, in m/s², gravity included.
  final double x;

  /// Acceleration along the y axis, in m/s², gravity included.
  final double y;

  /// Acceleration along the z axis, in m/s², gravity included.
  final double z;

  /// When the platform took the reading.
  ///
  /// On Android this is the sensor event's `uptimeMillis`, so it is monotonic
  /// rather than a wall clock. Durations between two samples are therefore
  /// meaningful and absolute values are not - which is all the detector needs,
  /// and it is why the detector measures elapsed time from these timestamps
  /// instead of calling `DateTime.now()`.
  final DateTime capturedAt;

  /// Standard gravity in m/s²: the divisor that turns a magnitude into G-force.
  ///
  /// 9.81 is the exact constant `AccidentSeverityService.computeImpactMagnitude`
  /// divides by, so both sides of the system compute the same number.
  static const double standardGravityMs2 = 9.81;

  /// The magnitude of the reading, `sqrt(x² + y² + z²)`, in m/s².
  ///
  /// This is the value `AccidentReportRequest.impactMagnitude` documents in its
  /// own comment; the report sends [magnitudeG] instead, because that is the
  /// unit the backend's thresholds actually compare against (see F6).
  double get magnitudeMs2 => math.sqrt(x * x + y * y + z * z);

  /// The same magnitude expressed in G-force, which is what severity is
  /// classified from.
  double get magnitudeG => magnitudeMs2 / standardGravityMs2;

  /// Whether this single reading is at or above [thresholdG].
  bool isAtOrAboveG(double thresholdG) => magnitudeG >= thresholdG;

  /// Whether this single reading is below [thresholdG].
  bool isBelowG(double thresholdG) => magnitudeG < thresholdG;

  /// The three axes at two decimals, for a diagnostic readout.
  String get formattedAxesMs2 =>
      '${x.toStringAsFixed(2)}, ${y.toStringAsFixed(2)}, ${z.toStringAsFixed(2)}';

  /// The magnitude at two decimals with its unit, for a diagnostic readout.
  String get formattedMagnitudeG => '${magnitudeG.toStringAsFixed(2)} G';

  @override
  String toString() =>
      'ImpactSample(x: $x, y: $y, z: $z, capturedAt: $capturedAt)';
}
