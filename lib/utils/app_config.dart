/// Static app-wide configuration.
///
/// Everything here is a compile-time constant, so it costs nothing at runtime
/// and can be overridden at build time (see [apiBaseUrl]).
class AppConfig {
  // Prevents this class from being instantiated - it only holds constants.
  AppConfig._();

  /// Shown in the OS task switcher and on the splash screen.
  static const String appName = 'Smart Accident Alert';

  /// Backend base URL, without a trailing slash.
  ///
  /// The Spring Boot backend listens on port 8081 and the app appends paths
  /// like `/api/auth/login` to this value.
  ///
  /// Defaults to the Android emulator address:
  ///   `10.0.2.2` is the emulator's alias for `localhost` on your computer.
  ///
  /// To run against a physical phone, pass your computer's LAN IP at build
  /// time instead of editing this file:
  ///
  ///   flutter run --dart-define=API_BASE_URL=http://192.168.1.5:8081
  ///
  /// A literal IP address is required here (not `localhost`), because on a
  /// real device `localhost` means the phone itself, not your computer.
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8081',
  );

  /// How long a single backend request may take before it is treated as a
  /// network failure. Kept generous because some backend calls (notably
  /// reporting an accident) block on SMS/voice-call providers.
  static const Duration apiTimeout = Duration(seconds: 20);

  /// How long to wait for one GPS fix before giving up.
  ///
  /// A cold fix indoors can take a long time, but the location screen and the
  /// accident path both need an answer eventually: an unbounded wait would
  /// leave the driver on a spinner, or stall an alert. 15 s is long enough
  /// for a warm fix and short enough to fail visibly.
  static const Duration locationFixTimeout = Duration(seconds: 15);

  /// How often a new GPS fix is taken while the location screen is open.
  ///
  /// The backend's `LocationController` documents a 5-second upload cadence,
  /// so the app samples at the same rate rather than inventing a second one.
  static const Duration locationRefreshInterval = Duration(seconds: 5);

  // ---------------------------------------------------------------------
  // Accident detection
  //
  // These values are NOT invented here. They are the mobile-side halves of
  // the thresholds the backend already enforces in `AccidentSeverityService`
  // and `AccidentService`. Keeping the two in step is the point: the app
  // classifies locally so it can react instantly, and the backend
  // re-classifies from the numbers it is sent. Where a value exists in
  // `application.properties`, the property name is quoted.
  // ---------------------------------------------------------------------

  /// Impact at or above which an event is MEDIUM.
  ///
  /// `AccidentSeverityService`: "LOW -> impact < 5G", property
  /// `accident.threshold.low`. Unit is G, matching the backend's
  /// `calculateSeverity`.
  static const double mediumImpactThresholdG = 5.0;

  /// Impact at or above which an event is HIGH.
  ///
  /// `AccidentSeverityService`: "HIGH -> impact >= 15G", property
  /// `accident.threshold.high`.
  static const double highImpactThresholdG = 15.0;

  /// Free-fall signal weight in the backend's false-positive score.
  ///
  /// `AccidentSeverityService.evaluateFalsePositive`: +50.
  static const int falsePositiveFreeFallWeight = 50;

  /// Low-pre-impact-speed signal weight.
  ///
  /// `AccidentSeverityService.evaluateFalsePositive`: +30.
  static const int falsePositiveLowSpeedWeight = 30;

  /// No-speed-drop-after-impact signal weight.
  ///
  /// `AccidentSeverityService.evaluateFalsePositive`: +30.
  static const int falsePositiveNoSpeedDropWeight = 30;

  /// Score at or above which an event is treated as a suspected false
  /// positive. Property `accident.falsepositive.score-threshold`.
  static const int falsePositiveScoreThreshold = 50;

  /// Below this pre-impact speed (km/h) a crash is suspicious.
  ///
  /// Property `accident.falsepositive.min-real-speed-kmh`.
  static const double falsePositiveMinRealCrashSpeedKmh = 8.0;

  /// Below this speed *reduction* (km/h), at speed, a crash is suspicious.
  ///
  /// Property `accident.falsepositive.min-speed-drop-kmh`.
  static const double falsePositiveMinSpeedDropKmh = 5.0;

  /// Pre-impact speed (km/h) at which the "no speed drop" signal applies.
  ///
  /// `AccidentSeverityService.evaluateFalsePositive` hard-codes `preSpeed >=
  /// 20.0` for that third signal; named here so the client uses the same bar.
  static const double falsePositiveSpeedDropAppliesAboveKmh = 20.0;

  /// Magnitude (in G) below which the accelerometer is considered to be in
  /// free fall.
  ///
  /// 0.5 G: a phone in free fall reads near zero on all three axes, while a
  /// phone resting on a seat reads about 1 G from gravity. The threshold is
  /// deliberately well below 1 G so ordinary bumps are not mistaken for a
  /// drop, and well above 0 so sensor noise is not either.
  static const double freeFallThresholdG = 0.5;

  /// How long the magnitude must stay under [freeFallThresholdG] to count as
  /// free fall.
  ///
  /// A single low sample is noise (the sensor can momentarily report near zero
  /// during a hard jolt). Requiring it to persist filters those out. 100 ms is
  /// a handful of samples at the ~50 Hz rate the accelerometer is sampled at.
  static const Duration freeFallMinimumDuration = Duration(milliseconds: 100);

  /// How long an impact spike must be gone before the detector accepts a new
  /// one.
  ///
  /// An impact is a spike, but the sensor rings around it for a moment; without
  /// a cooldown a single crash would report as several. 2 s also gives the
  /// confirmation flow time to open before another event could arrive.
  static const Duration impactCooldown = Duration(seconds: 2);

  /// Accelerometer sampling period.
  ///
  /// 20 ms is 50 Hz: high enough that a short impact spike is not missed
  /// between samples, low enough not to drain the battery. `sensors_plus`
  /// exposes this as a `Duration`, and `SensorInterval.normalInterval` is
  /// 200 ms (5 Hz) - too coarse for impact detection, which is why this is
  /// set explicitly.
  static const Duration accelerometerSamplingPeriod = Duration(
    milliseconds: 20,
  );

  /// Gyroscope sampling period, matching [accelerometerSamplingPeriod].
  static const Duration gyroscopeSamplingPeriod = Duration(milliseconds: 20);

  /// The confirmation window in the "Are you OK?" flow.
  ///
  /// Property `accident.confirmation.timeout-seconds: 30`. Note ANALYSIS.md
  /// finding F2: the **backend does not currently enforce this** - no
  /// scheduled task reads it. The client runs the countdown and reports
  /// `TIMEOUT`, which is the only thing that advances a CONFIRMING accident
  /// today. That is a backend limitation, documented in
  /// `docs/MILESTONE-2-NOTES.md`, not something the client can fix.
  static const Duration confirmationTimeout = Duration(seconds: 30);

  /// How many times the driver is asked "Are you OK?".
  ///
  /// Property `accident.confirmation.attempts: 3`. The backend also stores a
  /// per-accident `maxConfirmationAttempts`, reduced to 1 for a suspected
  /// false positive, and that value wins when the report response carries it.
  static const int confirmationAttempts = 3;

  /// Spoken prompts allowed per confirmation round.
  ///
  /// Requirement: "Voice prompt up to 3 times where supported." The count
  /// matches [confirmationAttempts] so each visual prompt can be accompanied
  /// by a spoken one.
  static const int voicePromptMaxRepeats = 3;

  /// Impact magnitude in G at which the detector accepts an impact.
  ///
  /// Deliberately below [mediumImpactThresholdG]: severity LOW is a real
  /// outcome the product supports - `AccidentService` still opens the "Are you
  /// OK?" confirmation for it - so the trigger has to be able to see an event
  /// the backend will classify LOW. 2.5G sits well above the ~1G a phone reads
  /// at rest and above ordinary handling, and well below the 5G MEDIUM
  /// boundary, so it errs towards detecting. That direction is the safe one for
  /// a life-safety app: a suspected false positive is confirmed rather than
  /// discarded, and the driver is asked.
  static const double impactTriggerThresholdG = 2.5;

  /// How long a confirmed free-fall stays attached to the next impact.
  ///
  /// A dropped phone free-falls for a tenth of a second and is then struck; a
  /// phone thrown onto a seat has the same shape. The latch exists so a
  /// free-fall only taints an impact that follows it closely. Five seconds is
  /// generous for that pairing and short enough that an unrelated drop earlier
  /// in the journey cannot mark a real crash as suspicious.
  static const Duration freeFallLatchWindow = Duration(seconds: 5);

  /// How long after an impact the post-impact GPS speed is sampled.
  ///
  /// The false-positive score needs a speed *after* the impact to tell a crash
  /// (which stops the vehicle) from a phone that merely fell. The window is
  /// longer than [impactCooldown] on purpose: sampling inside the cooldown
  /// would read a speed the impact had not yet had time to change.
  static const Duration postImpactSpeedWindow = Duration(seconds: 3);

  /// How often the confirmation countdown repaints.
  ///
  /// One second, because the driver is reading a number that must fall at the
  /// rate a clock does. A faster tick would burn battery to animate a digit
  /// that only changes once a second.
  static const Duration confirmationTickInterval = Duration(seconds: 1);

  /// The shortened confirmation window for a suspected phone drop.
  ///
  /// Mirrors `AccidentSeverityService.getRapidConfirmationTimeoutSeconds()`:
  /// a HIGH impact that looks like a thrown phone gets one short prompt rather
  /// than the full window, because waiting longer gains nothing. It is a
  /// shortcut, never a cancellation - if nobody answers, the alert still goes.
  static const Duration rapidConfirmationTimeout = Duration(seconds: 5);

  /// How often the spoken prompt repeats while the countdown runs.
  ///
  /// The requirement is "repeat the prompt up to 3 times"; this is the spacing
  /// between those repetitions. Five seconds is long enough for the sentence
  /// to finish at a normal speaking rate.
  static const Duration voicePromptInterval = Duration(seconds: 5);

  /// How long NEED HELP may wait for a GPS fix the impact was missing.
  ///
  /// The question is never delayed for GPS - it appears with whatever fix is in
  /// hand - but a fix that arrives during the countdown must still reach the
  /// report, and a crash recorded before the first fix is the normal case, not
  /// an edge case. At the moment the driver answers, the app therefore gives a
  /// fix this long to land before deciding the impact has no position.
  ///
  /// Three seconds, and deliberately shorter than
  /// [AppConfig.rapidConfirmationTimeout]: a driver who has just pressed NEED
  /// HELP must not be left watching a spinner while the alarm has stopped, and
  /// the GPS has already had the whole countdown to produce an answer. Waiting
  /// longer would trade a real delay in raising the alert for a marginal chance
  /// of a better coordinate.
  static const Duration confirmationLocationGrace = Duration(seconds: 3);

  /// How often the live sensor readout is refreshed in the UI.
  ///
  /// The accelerometer is sampled at 50 Hz ([accelerometerSamplingPeriod]) and
  /// the detector consumes every sample, but a human cannot read a display
  /// updating fifty times a second and rebuilding the widget tree that often is
  /// wasted work. The readout is throttled to 10 Hz; detection is not - it sees
  /// every sample regardless of when the screen last repainted.
  static const Duration sensorReadoutInterval = Duration(milliseconds: 100);
}
