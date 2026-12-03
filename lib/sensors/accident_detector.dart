import '../models/accident_severity.dart';
import '../models/detected_impact.dart';
import '../models/detection_state.dart';
import '../models/impact_sample.dart';
import '../models/rotation_sample.dart';
import '../utils/app_config.dart';

/// Turns a stream of accelerometer readings into "that was an impact".
///
/// Pure logic: no platform channel, no I/O, no clock of its own. It is fed
/// samples one at a time and answers with a [DetectedImpact] or nothing. That is
/// deliberate and it is what makes impact detection testable at all - the only
/// other way to exercise it is to crash a car.
///
/// Three parts of the backend's documented design live here, and every
/// threshold they use is read from [AppConfig] so this client and
/// `AccidentSeverityService` cannot drift apart:
///
/// 1. **Impact.** A sample at or above [AppConfig.impactTriggerThresholdG] is
///    an impact. The trigger sits below the MEDIUM threshold on purpose:
///    severity LOW is a real outcome the product supports - `AccidentService`
///    still asks the driver "Are you OK?" for it, with all three attempts - so
///    a trigger that only fired above 5G would make LOW unreachable.
/// 2. **Free-fall.** A magnitude held under [AppConfig.freeFallThresholdG] for
///    at least [AppConfig.freeFallMinimumDuration]. One low sample is sensor
///    noise; a sustained one is a phone in the air. It is latched for
///    [AppConfig.freeFallLatchWindow] and consumed by the next accepted impact,
///    which is exactly what the backend's `freeFallDetected` flag means.
/// 3. **Cooldown.** After an accepted impact nothing else is accepted for
///    [AppConfig.impactCooldown]. A spike rings for a moment, and without this
///    a single crash would be reported several times - and, once reporting
///    exists, would raise several alerts.
///
/// Timing is measured from the samples' own timestamps rather than from the
/// wall clock, so a test can describe a sequence in milliseconds and get the
/// same answer every run.
class AccidentDetector {
  /// The detector's current state, for the monitoring screen.
  DetectionState get state => _state;
  DetectionState _state = DetectionState.stopped;

  /// How many impacts have been accepted since [start].
  int get impactCount => _impactCount;
  int _impactCount = 0;

  /// The most recent gyroscope reading, attached to the next impact.
  ///
  /// Held rather than streamed onward because the detector's output is one
  /// record per impact, and the gyroscope's job is to be one field of it - see
  /// `RotationSample` for why it is not an input to any decision.
  RotationSample? get latestRotation => _latestRotation;
  RotationSample? _latestRotation;

  /// Timestamp of the previous accelerometer sample, for measuring elapsed
  /// time.
  DateTime? _previousSampleAt;

  /// How long the magnitude has been continuously under the free-fall
  /// threshold.
  ///
  /// Accumulated from per-sample steps rather than derived from a start
  /// timestamp, so that a platform which reports identical or out-of-order
  /// timestamps still accumulates plausible time instead of appearing to be in
  /// free-fall for zero milliseconds forever.
  Duration _freeFallDuration = Duration.zero;

  /// When a sustained free-fall was last confirmed, or null when none is live.
  DateTime? _freeFallDetectedAt;

  /// When the most recent impact was accepted, or null.
  DateTime? _lastImpactAt;

  /// Begins watching, resetting any latched state.
  ///
  /// Resetting is the point: a free-fall or cooldown captured in a previous
  /// session must not be attributed to an impact in this one.
  void start() {
    _state = DetectionState.monitoring;
    _previousSampleAt = null;
    _freeFallDuration = Duration.zero;
    _freeFallDetectedAt = null;
    _lastImpactAt = null;
  }

  /// Stops watching. Samples passed afterwards are ignored.
  ///
  /// [latestRotation] and [impactCount] survive, because the monitoring screen
  /// keeps showing the last reading and the running total after the driver
  /// switches off - clearing them would make the display look like the feature
  /// had been reset.
  void stop() {
    _state = DetectionState.stopped;
    _previousSampleAt = null;
    _freeFallDuration = Duration.zero;
    _freeFallDetectedAt = null;
  }

  /// Records a gyroscope reading to attach to the next impact.
  ///
  /// Ignored unless watching, so a sensor stream that outlives [stop] cannot
  /// keep updating a stopped detector.
  void observeRotation(RotationSample sample) {
    if (_state == DetectionState.stopped) {
      return;
    }

    _latestRotation = sample;
  }

  /// Consumes one accelerometer reading.
  ///
  /// Returns the impact when this particular reading was accepted as one, and
  /// null otherwise - which is the common case, since a 50 Hz stream produces
  /// roughly fifty nulls for every impact.
  ///
  /// The order of the checks below is significant and is commented where it
  /// matters.
  DetectedImpact? acceptImpactSample(
    ImpactSample sample, {
    bool isSimulated = false,
  }) {
    // A stopped detector consumes nothing. This is the guard that makes
    // "monitoring off" mean genuinely off rather than merely hidden.
    if (_state == DetectionState.stopped) {
      return null;
    }

    final DateTime now = sample.capturedAt;
    final Duration step = _takeStep(sample);

    _trackFreeFall(sample, now, step);
    _expireFreeFallLatch(now);

    final DetectedImpact? impact = _tryAcceptImpact(
      sample,
      now,
      isSimulated: isSimulated,
    );

    // Recompute the state only when no impact was accepted: an accepted impact
    // has already moved the detector into cooldown, and overwriting that here
    // would report the wrong state for the one sample that mattered most.
    if (impact == null) {
      _state = _stateFor(now);
    }

    return impact;
  }

  /// Measures the time since the previous sample, and remembers this one.
  ///
  /// Where the clock does not advance - identical timestamps, or one that steps
  /// backwards - the sampling period is used instead. That is the best estimate
  /// available, and it keeps free-fall accumulation working on a platform whose
  /// timestamp resolution is coarser than the sampling period.
  Duration _takeStep(ImpactSample sample) {
    final DateTime? previous = _previousSampleAt;
    _previousSampleAt = sample.capturedAt;

    if (previous == null) {
      return AppConfig.accelerometerSamplingPeriod;
    }

    final Duration elapsed = sample.capturedAt.difference(previous);

    if (elapsed > Duration.zero) {
      return elapsed;
    }

    return AppConfig.accelerometerSamplingPeriod;
  }

  /// Accumulates free-fall time and confirms it once it has lasted long enough.
  ///
  /// A reading back at or above the threshold breaks the run: a phone that was
  /// briefly weightless and is now being handled has not fallen.
  void _trackFreeFall(ImpactSample sample, DateTime now, Duration step) {
    if (sample.isBelowG(AppConfig.freeFallThresholdG)) {
      _freeFallDuration += step;

      if (_freeFallDuration >= AppConfig.freeFallMinimumDuration) {
        // Re-stamped on every qualifying sample, so the latch below expires
        // from the *end* of the free-fall rather than its beginning.
        _freeFallDetectedAt = now;
      }

      return;
    }

    _freeFallDuration = Duration.zero;
  }

  /// Drops a free-fall that is too old to be attached to an impact.
  ///
  /// Without this, a phone dropped earlier in the journey would mark a genuine
  /// crash minutes later as suspicious. The window is what makes the signal
  /// mean "immediately before the impact", which is what the backend's field
  /// documents.
  void _expireFreeFallLatch(DateTime now) {
    final DateTime? detectedAt = _freeFallDetectedAt;

    if (detectedAt == null) {
      return;
    }

    if (now.difference(detectedAt) > AppConfig.freeFallLatchWindow) {
      _freeFallDetectedAt = null;
      _freeFallDuration = Duration.zero;
    }
  }

  /// Accepts the sample as an impact when it is strong enough and not in
  /// cooldown.
  DetectedImpact? _tryAcceptImpact(
    ImpactSample sample,
    DateTime now, {
    bool isSimulated = false,
  }) {
    if (!sample.isAtOrAboveG(AppConfig.impactTriggerThresholdG)) {
      return null;
    }

    final DateTime? lastImpactAt = _lastImpactAt;

    if (lastImpactAt != null &&
        now.difference(lastImpactAt) < AppConfig.impactCooldown) {
      // Inside the cooldown: this is the sensor ringing around an impact that
      // was already accepted, not a second crash.
      return null;
    }

    // The free-fall flag is consumed, not merely read: one fall explains one
    // impact, and a second impact after it should not inherit the label.
    final bool freeFallDetected = _freeFallDetectedAt != null;

    _freeFallDetectedAt = null;
    _freeFallDuration = Duration.zero;
    _lastImpactAt = now;
    _impactCount++;
    _state = DetectionState.cooldown;

    final double magnitudeG = sample.magnitudeG;

    return DetectedImpact(
      accelerometer: sample,
      impactMagnitudeG: magnitudeG,
      severity: AccidentSeverity.classify(magnitudeG),
      freeFallDetected: freeFallDetected,
      detectedAt: now,
      gyroscope: _latestRotation,
      // Carried from the caller rather than inferred: the numbers can never
      // distinguish a simulated spike from a real one, and the confirmation
      // flow relies on this flag to avoid raising a real alert for a test.
      isSimulated: isSimulated,
    );
  }

  /// The state implied by the timestamps, when no impact is being accepted.
  DetectionState _stateFor(DateTime now) {
    final DateTime? lastImpactAt = _lastImpactAt;

    if (lastImpactAt != null &&
        now.difference(lastImpactAt) < AppConfig.impactCooldown) {
      return DetectionState.cooldown;
    }

    if (_freeFallDetectedAt != null) {
      return DetectionState.freeFall;
    }

    return DetectionState.monitoring;
  }
}
