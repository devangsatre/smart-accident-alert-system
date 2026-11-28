/// What the impact detector is doing right now.
///
/// Four states rather than a boolean "is monitoring", because the interesting
/// question on the monitoring screen is not whether it is running but *what it
/// has just seen*. A driver testing the detector needs to know that a free-fall
/// was recognised, and that an impact was accepted a moment ago, without
/// reading the sample list.
enum DetectionState {
  /// Not watching. No samples are being consumed, so nothing can be detected.
  stopped,

  /// Watching. Nothing unusual has been seen.
  monitoring,

  /// A **sustained** free-fall has been confirmed and is waiting for the impact
  /// that normally follows it.
  ///
  /// This is the state a dropped or thrown phone produces just before it lands,
  /// and it is the first of the three false-positive signals. Only a sustained
  /// low magnitude reaches it: a single sample under the threshold is sensor
  /// noise, and showing it would make the indicator flicker constantly.
  freeFall,

  /// An impact was accepted within the last `AppConfig.impactCooldown`, and
  /// further impacts are being ignored.
  ///
  /// Without this state a single crash would report several times as the sensor
  /// rang around it, and each report would look like a separate accident.
  cooldown;

  /// Whether the detector is consuming samples.
  bool get isRunning => this != DetectionState.stopped;

  /// Short label for the status chip.
  String get label => switch (this) {
    DetectionState.stopped => 'Stopped',
    DetectionState.monitoring => 'Watching',
    DetectionState.freeFall => 'Free fall',
    DetectionState.cooldown => 'Impact seen',
  };

  /// One sentence explaining what this state means to the driver.
  String get explanation => switch (this) {
    DetectionState.stopped =>
      'The sensors are not being read, so no impact can be detected.',
    DetectionState.monitoring =>
      'Readings are being checked against the impact thresholds. Nothing '
          'unusual so far.',
    DetectionState.freeFall =>
      'The phone has been falling for long enough to count. If an impact '
          'follows, it will be marked as a possible dropped phone.',
    DetectionState.cooldown =>
      'An impact has just been recorded. Further impacts are ignored briefly '
          'so one crash is not counted several times.',
  };
}
