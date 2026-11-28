import '../models/impact_sample.dart';
import '../models/rotation_sample.dart';

/// The device's accelerometer and gyroscope, as two streams of app-owned
/// samples.
///
/// An interface for exactly the reasons `LocationSource` is one: it keeps
/// `sensors_plus` behind a single implementation file so nothing else in the
/// app imports the plugin or sees a plugin type, and it lets a test drive the
/// detector with synthetic samples and no platform channel.
///
/// The second reason is the load-bearing one. Impact detection cannot be
/// verified any other way - a widget test has no accelerometer, and a person
/// testing by hand cannot produce a controlled 15 G spike - so if the detector
/// only accepted real sensor events, none of its logic could be tested at all.
/// Funnelling every reading through [ImpactSample] is what makes the detector's
/// unit tests possible.
abstract class MotionSource {
  /// The accelerometer readings, gravity included, in m/s².
  ///
  /// A broadcast stream, so several listeners may watch it - the detector
  /// consumes every event, and a diagnostic readout may also want them.
  /// Subscribing never fails for lack of permission: unlike location, motion
  /// sensors need no permission on either platform.
  ///
  /// Errors surface as [MotionUnavailableException] on the stream rather than
  /// being thrown at the caller, because a device without the sensor is a
  /// hardware fact the UI should explain, not a programming error.
  Stream<ImpactSample> accelerometerSamples();

  /// The gyroscope readings, in rad/s.
  ///
  /// The same contract as [accelerometerSamples].
  Stream<RotationSample> gyroscopeSamples();
}

/// Raised on a motion stream when the device cannot provide that reading.
///
/// A device with no accelerometer (or a platform channel that is not there) is
/// not a failure the driver can fix, but it *is* something the monitoring screen
/// must say out loud: silently never detecting an impact would look exactly
/// like a working detector that has not seen a crash yet, which is the worst
/// possible confusion in a safety app.
class MotionUnavailableException implements Exception {
  const MotionUnavailableException(this.message);

  /// Plain-language reason, safe to show to the driver.
  final String message;

  @override
  String toString() => 'MotionUnavailableException($message)';
}
