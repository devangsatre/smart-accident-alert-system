import '../utils/app_config.dart';

/// How serious a detected impact looks, judged from its magnitude in G.
///
/// A client-side mirror of `AccidentSeverityService.calculateSeverity` and the
/// backend's `Accident.AccidentSeverity` enum. The app classifies locally for
/// two reasons: the driver should see how bad the impact looked without a
/// server round trip, and the confirmation behaviour differs per severity in
/// the documented design. The backend re-classifies from the numbers a report
/// carries, and its answer is the one that counts - but because both sides read
/// the same thresholds ([AppConfig.mediumImpactThresholdG] and
/// [AppConfig.highImpactThresholdG]) they agree about the same crash.
///
/// The dangerous half of this type is what it implies. Higher severity means a
/// shorter confirmation is appropriate, never a skipped one: the backend
/// reduces a *suspected false positive* to a single confirmation attempt rather
/// than alerting silently, and its own comment says a suspicion is not proof.
enum AccidentSeverity {
  /// Impact below [AppConfig.mediumImpactThresholdG].
  low,

  /// Impact at or above [AppConfig.mediumImpactThresholdG] and below
  /// [AppConfig.highImpactThresholdG].
  medium,

  /// Impact at or above [AppConfig.highImpactThresholdG].
  high;

  /// Classifies an impact magnitude given in G-force.
  ///
  /// The order of the comparisons is the backend's and it matters: HIGH is
  /// tested first, so a magnitude sitting exactly on the high threshold is HIGH
  /// rather than MEDIUM. Both comparisons are inclusive, matching
  /// `calculateSeverity`'s `>=`.
  static AccidentSeverity classify(double impactMagnitudeG) {
    if (impactMagnitudeG >= AppConfig.highImpactThresholdG) {
      return AccidentSeverity.high;
    }

    if (impactMagnitudeG >= AppConfig.mediumImpactThresholdG) {
      return AccidentSeverity.medium;
    }

    return AccidentSeverity.low;
  }

  /// The name the backend uses on the wire.
  ///
  /// `Accident.severity` is `@Enumerated(EnumType.STRING)`, so a report has to
  /// send exactly `LOW`, `MEDIUM` or `HIGH`, and a response comes back spelling
  /// it the same way. Spelling it here means neither direction has to build the
  /// map.
  String get wireName => switch (this) {
    AccidentSeverity.low => 'LOW',
    AccidentSeverity.medium => 'MEDIUM',
    AccidentSeverity.high => 'HIGH',
  };

  /// Reads a band the backend sent, or null when the word is not one this app
  /// knows.
  ///
  /// Null rather than a default: a severity the app cannot read is not a reason
  /// to show the driver a band the backend never chose. The caller
  /// (`RecordedAccident.fromJson`) treats it as "the backend did not state
  /// this" and shows the magnitude instead.
  static AccidentSeverity? fromWireName(Object? value) {
    if (value is! String) {
      return null;
    }

    final String trimmed = value.trim().toUpperCase();

    for (final AccidentSeverity severity in AccidentSeverity.values) {
      if (severity.wireName == trimmed) {
        return severity;
      }
    }

    return null;
  }

  /// Short label for the driver-facing badge.
  String get label => switch (this) {
    AccidentSeverity.low => 'Low',
    AccidentSeverity.medium => 'Medium',
    AccidentSeverity.high => 'High',
  };

  /// One line explaining what this severity means for the confirmation flow.
  ///
  /// The wording follows `Accident.AccidentSeverity`'s own comments - LOW
  /// "ask driver 3 times", MEDIUM "shorter timeout", HIGH "immediate alert,
  /// no confirmation unless false-positive suspected".
  String get explanation => switch (this) {
    AccidentSeverity.low =>
      'Under ${AppConfig.mediumImpactThresholdG.toStringAsFixed(0)}G. The '
          'driver is asked "Are you OK?" and the full '
          '${AppConfig.confirmationAttempts} attempts are allowed.',
    AccidentSeverity.medium =>
      'Between ${AppConfig.mediumImpactThresholdG.toStringAsFixed(0)}G and '
          '${AppConfig.highImpactThresholdG.toStringAsFixed(0)}G. The driver '
          'is still asked, on a shorter window.',
    AccidentSeverity.high =>
      'At or above ${AppConfig.highImpactThresholdG.toStringAsFixed(0)}G. '
          'This is the band the backend treats as an immediate emergency '
          'unless a false-positive signal is suspected.',
  };

  /// Whether the backend would call this an immediate alert on its own.
  ///
  /// `AccidentSeverityService.requiresImmediateAlert`. Carried so the
  /// monitoring screen can say what the *backend* will decide, rather than
  /// implying the app has already decided it. The client never acts on this
  /// value by sending anything - see `AccidentDetectionService`.
  bool get requiresImmediateAlert => this == AccidentSeverity.high;
}
