import 'dart:async';

import '../models/location_sample.dart';
import '../services/location_service.dart';
import '../utils/app_config.dart';
import 'location_source.dart';

/// Keeps the GPS facts an impact record needs, and nothing else.
///
/// Split out of `AccidentDetectionService` because it is a separate job with a
/// separate failure mode. Everything here can fail for reasons that have
/// nothing to do with detection: the driver declined location permission, the
/// phone is indoors, the GPS has not locked yet. None of those are detection
/// failures and none of them may stop an impact being recorded - so they are
/// handled once, here, rather than at every call site.
///
/// Three things are provided:
///
/// * a **recent speed**, polled while the driver is being monitored. This is
///   what makes the pre-impact speed available *at* the moment of impact rather
///   than after it, and it is the whole reason this class exists instead of
///   reading `LocationService.latestFix` on demand: there is no time to take a
///   fix once a crash has happened.
/// * the **latest fix**, so an impact carries coordinates.
/// * a **post-impact speed**, sampled after a delay. It is the only way to tell
///   a crash (which slows the vehicle) from a phone that was merely dropped;
///   `FalsePositiveAssessment` scores it as its third signal.
///
/// Nothing here is required. A phone with no GPS at all still records impacts,
/// with the speed signals simply never firing - which is why every method
/// returns a nullable rather than throwing.
class ImpactLocationTracker {
  /// [locationService] is Phase 5's service; a test passes one backed by a
  /// fake source. The two durations default to `AppConfig` but are injectable
  /// so a test never has to wait real seconds for a post-impact speed.
  ImpactLocationTracker({
    required this.locationService,
    Duration? pollInterval,
    Duration? postImpactWindow,
  }) : _pollInterval = pollInterval ?? AppConfig.locationRefreshInterval,
       _postImpactWindow = postImpactWindow ?? AppConfig.postImpactSpeedWindow;

  /// The app's location service, which caches the last good fix.
  final LocationService locationService;

  /// Called once a new fix has been stored, from whichever path obtained it.
  ///
  /// A callback rather than a `ChangeNotifier` because there is exactly one
  /// subscriber and it wants the event, not a rebuild. It exists because a fix
  /// can arrive by three routes - the poll timer, an explicit [refresh], and the
  /// post-impact sample - and an accident recorded before the first fix has to
  /// pick up any of them. Hooking only the explicit refresh missed the poll,
  /// which is the route nearly every real fix takes.
  ///
  /// Mutable so `AccidentDetectionService` can attach it after construction,
  /// which is the point at which it has an impact the fix could belong to.
  void Function()? onFixTaken;

  final Duration _pollInterval;
  final Duration _postImpactWindow;

  Timer? _pollTimer;

  /// The fix currently being taken, if any.
  ///
  /// A fix can take up to `AppConfig.locationFixTimeout` to fail, which is
  /// longer than the poll interval, so without this guard a failing GPS would
  /// stack up overlapping attempts for the whole session.
  ///
  /// It holds the attempt rather than a bare flag so a second caller *joins* it
  /// instead of returning as though a fix had just been taken. A plain flag made
  /// "wait until there is a fix" impossible to express: the confirmation flow
  /// asks for a fix the instant an accident is detected, the poll may already be
  /// taking one, and the second call would return before that fix existed - so a
  /// report could go out without coordinates that were about to arrive.
  Future<void>? _inFlightFix;

  /// Bumped whenever polling stops, so a post-impact sample that was already
  /// waiting cannot land in a session that has moved on.
  int _generation = 0;

  LocationSample? _latestFix;

  /// The most recent fix this tracker obtained, or null before the first one.
  ///
  /// Kept here rather than read from `LocationService` on demand because it has
  /// to survive the service being asked for a fresher fix elsewhere: the fix
  /// that was in hand when an impact happened is the one the record needs.
  LocationSample? get latestFix => _latestFix;

  /// The speed of the most recent fix in km/h, or null when unknown.
  ///
  /// Null rather than zero when there is no fix at all. The distinction is
  /// load-bearing: `FalsePositiveAssessment` treats a speed below
  /// `falsePositiveMinRealCrashSpeedKmh` as suspicious, so reporting a missing
  /// GPS as "stationary" would manufacture suspicion out of a hardware failure.
  double? get latestSpeedKmh => _latestFix?.speedKmh;

  /// Begins polling for fixes, taking one immediately.
  ///
  /// Immediate because the first seconds of monitoring are exactly when a
  /// pre-impact speed would be missing otherwise.
  void start() {
    _generation++;
    _pollTimer?.cancel();

    unawaited(refresh());

    _pollTimer = Timer.periodic(_pollInterval, (_) => unawaited(refresh()));
  }

  /// Stops polling.
  ///
  /// [latestFix] survives, because the last known position is still the best
  /// answer available for an impact that has already been recorded.
  void stop() {
    _generation++;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  /// Stops polling and invalidates anything in flight.
  void dispose() => stop();

  /// Waits until a fix exists, taking up to [attempts] attempts.
  ///
  /// This is the one call the confirmation flow makes when it needs a position
  /// *now*. [refresh] alone is not enough for that, and the reason is the join
  /// above: an attempt started earlier may already have failed, and awaiting it
  /// returns immediately with no fix even though a fresh attempt would have
  /// succeeded - which is exactly the case of GPS coming good during the
  /// countdown. So this awaits any in-flight attempt and then, if there is still
  /// no fix, tries again.
  ///
  /// Deterministic and bounded: [attempts] caps the work, so a device with no
  /// GPS costs a known number of failed attempts rather than a loop against the
  /// clock. The caller is still expected to bound the whole thing (see
  /// `AccidentConfirmationController`), because a single attempt can itself take
  /// up to `AppConfig.locationFixTimeout`.
  ///
  /// Leaves [latestFix] untouched when nothing can be obtained, so a failed
  /// retry never discards a good older fix.
  Future<void> waitForFix({int attempts = 2}) async {
    final int tries = attempts < 1 ? 1 : attempts;

    for (int attempt = 0; attempt < tries; attempt++) {
      final Future<void>? inFlight = _inFlightFix;

      if (inFlight != null) {
        await inFlight;
      } else {
        await refresh();
      }

      if (_latestFix != null) {
        return;
      }
    }
  }

  /// Takes one fix now, if one can be taken.
  ///
  /// Silently does nothing when it cannot: a failed fix leaves [latestFix]
  /// pointing at the last good one, and never replaces it with nothing.
  Future<void> refresh() {
    final Future<void>? inFlight = _inFlightFix;

    if (inFlight != null) {
      // Someone is already taking a fix. Await theirs rather than starting a
      // second one, so a caller that says "I need a position now" gets an answer
      // about a fix that exists rather than one that was merely started.
      return inFlight;
    }

    final Future<void> attempt = _takeFixOrNull().then((_) {});

    _inFlightFix = attempt;

    return attempt.whenComplete(() {
      // Cleared only if this attempt is still the current one: a fix that
      // arrived, completed and was replaced before this ran must not null out
      // its successor.
      if (identical(_inFlightFix, attempt)) {
        _inFlightFix = null;
      }
    });
  }

  /// Waits [AppConfig.postImpactSpeedWindow], then returns the vehicle's speed.
  ///
  /// Returns null when there is no fix - because permission is missing, because
  /// the phone is indoors, or because monitoring stopped while waiting. A null
  /// simply means the third false-positive signal cannot fire, which is the
  /// honest outcome; scoring it as zero would flag every GPS-less impact as
  /// suspicious.
  Future<double?> speedAfterImpact() async {
    final int generation = _generation;

    await Future<void>.delayed(_postImpactWindow);

    // Monitoring stopped, or a new session started, while this was waiting.
    // The speed would belong to the wrong moment, so it is dropped.
    if (generation != _generation) {
      return null;
    }

    final LocationSample? fix = await _takeFixOrNull();
    return fix?.speedKmh;
  }

  /// Takes one fix, storing it on success and returning null on any failure.
  ///
  /// Every route to a fix funnels through here - the poll, an explicit
  /// [refresh], and the post-impact sample - which is what makes [onFixTaken] a
  /// single reliable place to announce one.
  Future<LocationSample?> _takeFixOrNull() async {
    try {
      final LocationSample fix = await locationService.takeFix();
      _latestFix = fix;

      // Announced only once the fix is stored, so a listener reading
      // [latestFix] sees the new value rather than the previous one.
      onFixTaken?.call();

      return fix;
    } on LocationUnavailableException {
      // The expected failure: no permission, no services, or no fix. Not an
      // error worth propagating - see the class comment.
      return null;
    }
  }
}
