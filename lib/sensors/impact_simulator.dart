import '../models/accident_severity.dart';
import '../models/impact_sample.dart';
import '../models/rotation_sample.dart';
import '../utils/app_config.dart';

/// A matched set of synthetic readings for one simulated event.
///
/// Both sensors are bundled because a real impact arrives on both, and because
/// a report carries both triples: simulating only the accelerometer would leave
/// the gyroscope fields of the resulting record empty and make the monitoring
/// screen less honest about what a real detection looks like.
class SimulatedMotion {
  const SimulatedMotion({
    required this.accelerometerSamples,
    required this.rotationSample,
  });

  /// The readings to feed the detector, in order.
  ///
  /// For a plain impact this is a resting reading followed by the spike. For a
  /// simulated drop it is a resting reading, a sustained free-fall, then the
  /// spike - the shape the free-fall check exists to recognise.
  final List<ImpactSample> accelerometerSamples;

  /// One gyroscope reading to submit alongside them.
  final RotationSample rotationSample;
}

/// Builds synthetic motion readings for the monitoring screen's test controls.
///
/// This exists because the detector cannot be tried out honestly any other way.
/// A driver will not crash to check that detection works, and a developer
/// testing on a desk cannot produce a controlled 15 G spike by hand - so the
/// application ships buttons that feed the detector the shapes it is meant to
/// recognise, and this class builds those shapes.
///
/// It is not a mock and not a test double: the samples go through exactly the
/// same [ImpactSample] path a real sensor reading takes, with the thresholds,
/// free-fall accumulation and cooldown all doing their normal work. The only
/// thing that is synthetic is the numbers.
///
/// Everything is placed on the z axis at a chosen G magnitude. That is not
/// physical - a real impact is spread across three axes - but it makes the
/// magnitude exact, which is what makes a test assertion readable.
class ImpactSimulator {
  // Not instantiable: it only holds constants and builders.
  ImpactSimulator._();

  /// Magnitude of an impact classified LOW: above the detector trigger and
  /// below the MEDIUM threshold.
  static const double lowMagnitudeG = 3.5;

  /// Magnitude of an impact classified MEDIUM: between the two thresholds.
  static const double mediumMagnitudeG = 9.0;

  /// Magnitude of an impact classified HIGH: at or above the high threshold.
  static const double highMagnitudeG = 22.0;

  /// Magnitude a phone resting on a seat reads: ordinary gravity.
  static const double atRestMagnitudeG = 1.0;

  /// Magnitude during the simulated fall: well under the free-fall threshold,
  /// so the run accumulates and the latch is set.
  static const double freeFallMagnitudeG = 0.2;

  /// How many sample periods of free-fall the simulated drop lasts.
  ///
  /// Derived from the configured minimum rather than hard-coded, so the
  /// simulation keeps working if the threshold is ever tuned: one sample to
  /// exceed the minimum, plus one for margin.
  static int get _freeFallSampleCount =>
      1 +
      (AppConfig.freeFallMinimumDuration.inMicroseconds /
              AppConfig.accelerometerSamplingPeriod.inMicroseconds)
          .ceil();

  /// The impact magnitude that produces [severity].
  ///
  /// Within each band rather than on a boundary, because a value exactly on a
  /// threshold tests the comparison operator rather than the band - and the
  /// boundary cases are covered directly by the severity tests instead.
  static double magnitudeGFor(AccidentSeverity severity) => switch (severity) {
    AccidentSeverity.low => lowMagnitudeG,
    AccidentSeverity.medium => mediumMagnitudeG,
    AccidentSeverity.high => highMagnitudeG,
  };

  /// Readings for a plain impact of [severity], with no free-fall before it.
  ///
  /// The leading resting sample is not padding: the detector measures elapsed
  /// time between samples, and a first sample has nothing to measure against.
  /// Starting from rest is also what a phone on a mount looks like.
  static SimulatedMotion impact(
    AccidentSeverity severity, {
    DateTime? startedAt,
  }) {
    final DateTime start = startedAt ?? DateTime.now();
    final Duration step = AppConfig.accelerometerSamplingPeriod;

    return SimulatedMotion(
      accelerometerSamples: <ImpactSample>[
        _restingSample(start),
        _impactSample(start.add(step), magnitudeGFor(severity)),
      ],
      rotationSample: _rotationSample(start.add(step)),
    );
  }

  /// Readings for a sustained free-fall followed by an impact of [severity].
  ///
  /// This is the dropped-phone shape, and the reason the simulation is worth
  /// having: it is the one case where the app should record an impact *and*
  /// flag it as suspicious, so it is the case that demonstrates the
  /// false-accident checks actually working rather than merely existing.
  static SimulatedMotion freeFallThenImpact(
    AccidentSeverity severity, {
    DateTime? startedAt,
  }) {
    final DateTime start = startedAt ?? DateTime.now();
    final Duration step = AppConfig.accelerometerSamplingPeriod;

    final List<ImpactSample> samples = <ImpactSample>[_restingSample(start)];

    // The fall itself. Timestamps advance by the sampling period, which is what
    // lets the detector accumulate enough duration to confirm free-fall.
    for (int index = 0; index < _freeFallSampleCount; index++) {
      samples.add(_sampleAt(start.add(step * (index + 1)), freeFallMagnitudeG));
    }

    // The landing, one sampling period after the last airborne reading, so the
    // free-fall latch is still live when the impact is accepted.
    final DateTime impactAt = start.add(step * (_freeFallSampleCount + 1));
    samples.add(_impactSample(impactAt, magnitudeGFor(severity)));

    return SimulatedMotion(
      accelerometerSamples: samples,
      rotationSample: _rotationSample(impactAt),
    );
  }

  /// A reading at rest, with gravity on one axis.
  static ImpactSample _restingSample(DateTime at) =>
      _sampleAt(at, atRestMagnitudeG);

  /// A reading at the impact trigger, which is just a resting reading with a
  /// large magnitude.
  static ImpactSample _impactSample(DateTime at, double magnitudeG) =>
      _sampleAt(at, magnitudeG);

  /// One sample with the whole magnitude on the z axis.
  ///
  /// `ImpactSample.magnitudeG` is `sqrt(x²+y²+z²)/9.81`, so putting everything
  /// on z yields exactly [magnitudeG] - which is what makes an assertion read
  /// as the number the caller asked for.
  static ImpactSample _sampleAt(DateTime at, double magnitudeG) {
    return ImpactSample(
      x: 0,
      y: 0,
      z: magnitudeG * ImpactSample.standardGravityMs2,
      capturedAt: at,
    );
  }

  /// A plausible rotation reading for a collision.
  ///
  /// 1.5 rad/s is roughly 86°/s - a real but unremarkable tumble. The exact
  /// value carries no meaning: `RotationSample` is recorded and reported, never
  /// classified on, so nothing downstream reads it as a signal.
  static RotationSample _rotationSample(DateTime at) {
    return RotationSample(x: 0.4, y: 1.2, z: 0.3, capturedAt: at);
  }
}
