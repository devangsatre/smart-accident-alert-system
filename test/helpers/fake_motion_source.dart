import 'dart:async';

import 'package:accident_alert_app/models/impact_sample.dart';
import 'package:accident_alert_app/models/rotation_sample.dart';
import 'package:accident_alert_app/sensors/motion_source.dart';

/// A [MotionSource] a test can drive by hand.
///
/// Exists for the same reason `FakeLocationSource` does: a widget or unit test
/// has no accelerometer, and impact detection is the one thing in the app that
/// cannot be exercised by hand either - nobody crashes a car to run a test. So
/// the detector is fed synthetic samples through this fake, on exactly the path
/// a real reading takes.
///
/// The counters are the point of the fake rather than a convenience: the
/// lifecycle behaviour worth asserting is about *how many* streams were opened
/// (a restart must not leave two live subscriptions double-counting impacts),
/// and that is only visible if the fake records every call.
class FakeMotionSource implements MotionSource {
  /// The accelerometer stream, exposed by [accelerometerSamples].
  final StreamController<ImpactSample> _accelerometer =
      StreamController<ImpactSample>.broadcast();

  /// The gyroscope stream, exposed by [gyroscopeSamples].
  final StreamController<RotationSample> _gyroscope =
      StreamController<RotationSample>.broadcast();

  /// How many times [accelerometerSamples] has been called.
  int accelerometerStreamRequests = 0;

  /// How many times [gyroscopeSamples] has been called.
  int gyroscopeStreamRequests = 0;

  /// When set, [accelerometerSamples] throws this instead of returning a
  /// stream - which is what a device with no sensor does when a plugin is
  /// missing its platform implementation.
  Object? accelerometerUnavailable;

  /// The gyroscope equivalent of [accelerometerUnavailable].
  Object? gyroscopeUnavailable;

  @override
  Stream<ImpactSample> accelerometerSamples() {
    accelerometerStreamRequests++;

    final Object? error = accelerometerUnavailable;
    if (error != null) {
      throw error;
    }

    return _accelerometer.stream;
  }

  @override
  Stream<RotationSample> gyroscopeSamples() {
    gyroscopeStreamRequests++;

    final Object? error = gyroscopeUnavailable;
    if (error != null) {
      throw error;
    }

    return _gyroscope.stream;
  }

  /// Pushes one accelerometer reading to whoever is listening.
  void emitImpact(ImpactSample sample) => _accelerometer.add(sample);

  /// Pushes one gyroscope reading to whoever is listening.
  void emitRotation(RotationSample sample) => _gyroscope.add(sample);

  /// Fails the accelerometer stream, the way a sensor dropping out does.
  void failAccelerometer(Object error) => _accelerometer.addError(error);

  /// Fails the gyroscope stream.
  void failGyroscope(Object error) => _gyroscope.addError(error);

  /// Closes both streams. Call from `tearDown` so a test never leaves a live
  /// controller behind - an open broadcast controller keeps the test's zone
  /// alive and the suite reports a leak.
  Future<void> close() async {
    await _accelerometer.close();
    await _gyroscope.close();
  }
}

/// One accelerometer reading with the whole magnitude on the z axis.
///
/// Putting everything on z makes `ImpactSample.magnitudeG` exactly
/// [magnitudeG], so an assertion reads as the number the test asked for rather
/// than a rounded approximation of it.
ImpactSample sampleImpactAt(DateTime at, {double magnitudeG = 1.0}) {
  return ImpactSample(
    x: 0,
    y: 0,
    z: magnitudeG * ImpactSample.standardGravityMs2,
    capturedAt: at,
  );
}

/// One gyroscope reading, at a fixed and unremarkable rotation rate.
RotationSample sampleRotationAt(DateTime at) {
  return RotationSample(x: 0.4, y: 1.2, z: 0.3, capturedAt: at);
}
