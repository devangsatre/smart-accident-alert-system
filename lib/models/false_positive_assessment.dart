import '../utils/app_config.dart';

/// The scored verdict of the app's false-accident checks.
///
/// A direct mirror of `AccidentSeverityService.FalsePositiveResult` and its
/// `evaluateFalsePositive`: a weighted sum of suspicious signals, compared
/// against [AppConfig.falsePositiveScoreThreshold]. The signal weights and the
/// threshold live in [AppConfig] because they are the backend's `@Value`
/// properties (`accident.falsepositive.*`), and keeping them in one place is
/// what stops the two halves of the system scoring the same event differently.
///
/// The design point worth keeping intact - and the backend's own comment says
/// it - is that a suspicion is **not** proof and **not** a reason to stay
/// silent. It shortens the confirmation window; it never suppresses an alert.
/// `AccidentService` demonstrates the intent: a suspected false positive is
/// still persisted and still goes to `CONFIRMING`, just with
/// `maxConfirmationAttempts = 1`. Anything built on top of this class must
/// behave the same way.
class FalsePositiveAssessment {
  const FalsePositiveAssessment({
    required this.suspected,
    required this.score,
    required this.reasons,
  });

  /// Evaluates the three documented signals and scores them.
  ///
  /// * **Free-fall before impact** (+[AppConfig.falsePositiveFreeFallWeight]) -
  ///   the signature of a dropped or thrown phone.
  /// * **Low pre-impact speed** (+[AppConfig.falsePositiveLowSpeedWeight]) -
  ///   the vehicle was barely moving, so a crash is implausible.
  /// * **No speed drop after impact**
  ///   (+[AppConfig.falsePositiveNoSpeedDropWeight]) - the vehicle was moving
  ///   fast enough that a real crash should have slowed it, and it did not.
  ///
  /// [preImpactSpeedKmh] and [postImpactSpeedKmh] are nullable because a GPS
  /// speed may genuinely be unknown - `LocationSample.speedKmh` is null rather
  /// than zero for exactly that case, and the backend skips a null signal
  /// rather than scoring it. Scoring a missing speed as "stationary" would
  /// manufacture suspicion out of a GPS failure.
  ///
  /// [postImpactSpeedKmh] is normally null on the first call, because the
  /// post-impact fix has not arrived yet; `DetectedImpact` recomputes this
  /// assessment when it does, which is why the assessment is derived rather
  /// than stored.
  factory FalsePositiveAssessment.evaluate({
    required bool freeFallDetected,
    double? preImpactSpeedKmh,
    double? postImpactSpeedKmh,
  }) {
    int score = 0;
    final List<String> reasons = <String>[];

    // Signal 1: a free-fall immediately before the impact. Worth the heaviest
    // weight on its own - 50 is the score threshold by itself - because the
    // shape is so specific.
    if (freeFallDetected) {
      score += AppConfig.falsePositiveFreeFallWeight;
      reasons.add('free-fall detected before impact');
    }

    final double? preSpeed = preImpactSpeedKmh;

    // Signal 2: the vehicle was barely moving. Guarded on `>= 0` because a
    // negative speed is a broken reading, not a slow one.
    if (preSpeed != null &&
        preSpeed >= 0 &&
        preSpeed < AppConfig.falsePositiveMinRealCrashSpeedKmh) {
      score += AppConfig.falsePositiveLowSpeedWeight;
      reasons.add('low pre-impact speed (${preSpeed.toStringAsFixed(1)} km/h)');
    }

    final double? postSpeed = postImpactSpeedKmh;

    // Signal 3: fast enough that a real crash should have slowed the vehicle,
    // and it did not. The 20 km/h bar is hard-coded in the backend's scorer and
    // named in AppConfig so both sides use it.
    if (preSpeed != null &&
        postSpeed != null &&
        preSpeed >= AppConfig.falsePositiveSpeedDropAppliesAboveKmh &&
        postSpeed >= 0 &&
        (preSpeed - postSpeed) < AppConfig.falsePositiveMinSpeedDropKmh) {
      score += AppConfig.falsePositiveNoSpeedDropWeight;
      reasons.add('impact without significant speed reduction');
    }

    return FalsePositiveAssessment(
      suspected: score >= AppConfig.falsePositiveScoreThreshold,
      score: score,
      reasons: List<String>.unmodifiable(reasons),
    );
  }

  /// Whether the score reached [AppConfig.falsePositiveScoreThreshold].
  ///
  /// A reason to confirm faster. Never a reason to stay silent.
  final bool suspected;

  /// The weighted sum of the signals that fired.
  ///
  /// Kept alongside [suspected] rather than collapsed into it, because "how
  /// suspicious" is more useful than a boolean - the backend stores it as
  /// `Accident.falsePositiveScore` for the same reason.
  final int score;

  /// One phrase per signal that fired, in the backend's wording.
  ///
  /// Human-readable and meant to be shown: the driver-facing screen lists them
  /// so a suspected event is explained rather than merely flagged.
  final List<String> reasons;

  /// Nothing suspicious: no signal fired.
  static const FalsePositiveAssessment clean = FalsePositiveAssessment(
    suspected: false,
    score: 0,
    reasons: <String>[],
  );

  /// Whether any signal fired at all, which is distinct from [suspected].
  bool get hasSignals => reasons.isNotEmpty;

  /// The backend's `reasonSummary()`: the reasons joined, or an explicit
  /// "nothing" so a caller never renders an empty string.
  String get summary =>
      reasons.isEmpty ? 'No suspicious signals' : reasons.join('; ');

  /// What this verdict means for the confirmation flow.
  ///
  /// Stated once here so a screen does not have to re-derive it, and so the
  /// "never suppress" rule is visible where the score is.
  String get consequence => suspected
      ? 'Treated as suspicious: the driver is asked once instead of '
            '${AppConfig.confirmationAttempts} times. The alert is still '
            'raised if there is no answer.'
      : 'No signal was suspicious, so the normal confirmation applies.';
}
