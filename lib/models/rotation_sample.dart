import 'dart:math' as math;

/// One gyroscope reading: how fast the phone is rotating about three axes.
///
/// Captured and reported alongside the accelerometer, because
/// `AccidentReportRequest` carries both triples and `Accident` stores both.
///
/// It is deliberately **not** an input to severity and not part of the
/// false-positive score. The backend's `AccidentSeverityService` derives
/// severity from the accelerometer magnitude alone, and its
/// `evaluateFalsePositive` scores three signals, none of them rotation.
/// Inventing a second classification rule on the client would make the two
/// halves of the system disagree about the same crash, and the backend's answer
/// is the one that decides whether an ambulance is called. So this type exists
/// to carry the raw signal faithfully and for nothing else.
class RotationSample {
  const RotationSample({
    required this.x,
    required this.y,
    required this.z,
    required this.capturedAt,
  });

  /// Rate of rotation about the x axis, in radians per second.
  final double x;

  /// Rate of rotation about the y axis, in radians per second.
  final double y;

  /// Rate of rotation about the z axis, in radians per second.
  final double z;

  /// When the platform took the reading.
  ///
  /// Same caveat as `ImpactSample.capturedAt`: on Android this is a monotonic
  /// platform clock, so only differences between two readings are meaningful.
  final DateTime capturedAt;

  /// Radians to degrees, for the readout.
  ///
  /// Radians per second is far less intuitive to read than degrees per second,
  /// and the diagnostic screen is for a human. The reported value stays in
  /// rad/s, matching `AccidentReportRequest.gyroscopeX`.
  static const double _degreesPerRadian = 180 / math.pi;

  /// The combined rotation rate, `sqrt(x² + y² + z²)`, in radians per second.
  ///
  /// A magnitude rather than signed axes: "how violently is this phone
  /// spinning" is the only question the readout asks of a gyroscope.
  double get magnitudeRadPerSec => math.sqrt(x * x + y * y + z * z);

  /// The same combined rate in degrees per second.
  double get magnitudeDegreesPerSec => magnitudeRadPerSec * _degreesPerRadian;

  /// The three axes at two decimals, in rad/s, for a diagnostic readout.
  String get formattedAxesRadPerSec =>
      '${x.toStringAsFixed(2)}, ${y.toStringAsFixed(2)}, ${z.toStringAsFixed(2)}';

  /// The combined rate at one decimal with its unit, for a diagnostic readout.
  String get formattedMagnitudeDegreesPerSec =>
      '${magnitudeDegreesPerSec.toStringAsFixed(1)} °/s';

  @override
  String toString() =>
      'RotationSample(x: $x, y: $y, z: $z, capturedAt: $capturedAt)';
}
