import 'dart:async';

import 'package:sensors_plus/sensors_plus.dart' as sensors;

import '../models/impact_sample.dart';
import '../models/rotation_sample.dart';
import '../utils/app_config.dart';
import 'motion_source.dart';

/// The real [MotionSource]: `sensors_plus` behind the app's own types.
///
/// This is the only file in the app that imports `sensors_plus`. Everything
/// above it deals in [ImpactSample] and [RotationSample], so replacing the
/// plugin - or substituting a fake in a test - touches nothing else.
///
/// Two translations happen here, and both matter:
///
/// * `AccelerometerEvent`/`GyroscopeEvent` become the app's sample types. The
///   plugin's `timestamp` is carried across unchanged; on Android it is the
///   sensor event's `uptimeMillis`, which is monotonic, and the detector relies
///   on differences between timestamps rather than their absolute values.
/// * Sampling periods come from [AppConfig], which sets them explicitly at
///   50 Hz. The plugin's own default, `SensorInterval.normalInterval`, is 5 Hz:
///   ten times too slow, and a spike that lasts a few tens of milliseconds
///   would simply fall between two samples and never be seen.
///
/// A device without the sensor, or a platform channel that is not wired up
/// (which is what a widget test would hit), surfaces as a
/// [MotionUnavailableException] on the stream rather than as an unhandled
/// platform error. See that type for why it is worth saying out loud.
class SensorsPlusMotionSource implements MotionSource {
  /// Creates the adapter.
  const SensorsPlusMotionSource();

  @override
  Stream<ImpactSample> accelerometerSamples() {
    return _translateErrors(
      sensors
          .accelerometerEventStream(
            samplingPeriod: AppConfig.accelerometerSamplingPeriod,
          )
          .map(_impactFrom),
      'This device could not be read for acceleration. It may have no '
      'accelerometer.',
    );
  }

  @override
  Stream<RotationSample> gyroscopeSamples() {
    return _translateErrors(
      sensors
          .gyroscopeEventStream(
            samplingPeriod: AppConfig.gyroscopeSamplingPeriod,
          )
          .map(_rotationFrom),
      'This device could not be read for rotation. It may have no gyroscope.',
    );
  }

  /// Converts one plugin accelerometer event into the app's own type.
  ///
  /// No unit conversion: `sensors_plus` already reports m/s² with gravity
  /// included, which is exactly what `AccidentReportRequest` documents and what
  /// `ImpactSample` expects.
  static ImpactSample _impactFrom(sensors.AccelerometerEvent event) {
    return ImpactSample(
      x: event.x,
      y: event.y,
      z: event.z,
      capturedAt: event.timestamp,
    );
  }

  /// Converts one plugin gyroscope event into the app's own type.
  ///
  /// Also no conversion: the plugin reports rad/s, matching
  /// `AccidentReportRequest.gyroscopeX`.
  static RotationSample _rotationFrom(sensors.GyroscopeEvent event) {
    return RotationSample(
      x: event.x,
      y: event.y,
      z: event.z,
      capturedAt: event.timestamp,
    );
  }

  /// Rewrites any stream error as a typed, worded [MotionUnavailableException].
  ///
  /// A transformer rather than `handleError` because the substitution has to be
  /// explicit: what comes out of a plugin channel is a `MissingPluginException`,
  /// a `PlatformException` or something the plugin adds later, none of which
  /// the UI should have to pattern-match on. One catch-all is the right
  /// trade-off here - the alternative, on a safety app, is an unhandled
  /// platform error taking down the screen that is meant to be watching for a
  /// crash.
  static Stream<T> _translateErrors<T>(Stream<T> source, String message) {
    return source.transform(
      StreamTransformer<T, T>.fromHandlers(
        handleData: (T value, EventSink<T> sink) => sink.add(value),
        handleError: (Object error, StackTrace stackTrace, EventSink<T> sink) =>
            sink.addError(MotionUnavailableException(message), stackTrace),
      ),
    );
  }
}
