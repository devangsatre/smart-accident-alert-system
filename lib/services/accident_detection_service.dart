import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/detected_impact.dart';
import '../models/detection_state.dart';
import '../models/impact_sample.dart';
import '../models/location_sample.dart';
import '../models/rotation_sample.dart';
import '../sensors/accident_detector.dart';
import '../sensors/impact_location_tracker.dart';
import '../sensors/impact_simulator.dart';
import '../sensors/motion_source.dart';
import '../utils/app_config.dart';
import 'location_service.dart';

/// Watches the motion sensors and reports an impact, with GPS attached.
///
/// This is the layer that joins the three things an accident record needs: the
/// accelerometer and gyroscope streams from [MotionSource], the documented
/// decision logic in [AccidentDetector], and the speed and coordinates from
/// Phase 5's [LocationService] by way of [ImpactLocationTracker].
///
/// **What this class deliberately does not do is raise an alert.** It has no
/// `ApiClient` and no route to the backend, so the detection layer cannot send
/// an SMS, place a call or write an accident row even by mistake. That boundary
/// is the point, and it is a requirement rather than a preference:
///
/// * The confirmation flow and the dispatch belong to the backend.
///   `AccidentService` owns `maxConfirmationAttempts`, the severity
///   re-classification and the escalation to SMS, email, WhatsApp and the
///   ambulance. Sending from here would duplicate a decision the server is
///   designed to make, and the server's answer is the one that counts.
/// * ANALYSIS.md finding F1 shows the report endpoint commits its side effects
///   *before* it reports success, so a retrying client can place a second
///   ambulance call. That path needs an idempotency key before any client may
///   trigger it, which is the reporting phase's work, not this one's.
/// * A dropped phone is the common false positive. A detection layer that could
///   dial an ambulance on its own is therefore one bug away from doing it for a
///   phone that fell off a seat.
///
/// It is a [ChangeNotifier] rather than a stream of snapshots because the screen
/// both reads state and drives it (start, stop, simulate), and a listenable
/// handles both without the screen owning subscriptions of its own. Notification
/// is throttled - see [AppConfig.sensorReadoutInterval] - so a 50 Hz sensor does
/// not rebuild the UI 50 times a second.
class AccidentDetectionService extends ChangeNotifier {
  /// Every collaborator is injectable. [detector] and [locationTracker] default
  /// to real ones; tests supply a fake [motionSource] and a tracker with short
  /// durations so nothing has to wait real seconds.
  AccidentDetectionService({
    required this.motionSource,
    required LocationService locationService,
    AccidentDetector? detector,
    ImpactLocationTracker? locationTracker,
  }) : detector = detector ?? AccidentDetector(),
       locationTracker =
           locationTracker ??
           ImpactLocationTracker(locationService: locationService) {
    // A fix obtained at any point - the poll, the confirmation flow's refresh,
    // or the post-impact sample - is offered to the record held here. See
    // [_onFixTaken].
    this.locationTracker.onFixTaken = _onFixTaken;
  }

  /// The device's accelerometer and gyroscope.
  final MotionSource motionSource;

  /// The impact state machine.
  final AccidentDetector detector;

  /// The GPS context for an impact.
  final ImpactLocationTracker locationTracker;

  StreamSubscription<ImpactSample>? _accelerometerSubscription;
  StreamSubscription<RotationSample>? _gyroscopeSubscription;

  Timer? _postImpactTimer;

  /// When the screen was last told to repaint; see [_notifyReadout].
  DateTime? _lastReadoutAt;

  bool _isDisposed = false;

  /// Bumped on every start and stop, so a subscription belonging to a previous
  /// session is recognisable and its events can be dropped.
  ///
  /// Without this, the tail of a stop - the detach plus whatever cancel is
  /// still completing underneath it - can overlap a new start, and a sample
  /// from the outgoing subscription would be fed to the freshly started
  /// detector, counting an impact against a session that never saw it.
  int _sessionGeneration = 0;

  ImpactSample? _latestAccelerometer;

  DetectedImpact? _latestImpact;

  String? _accelerometerError;

  String? _gyroscopeError;

  /// The newest accelerometer reading, for the live readout.
  ///
  /// Null before the first sample, which is also what an unsupported device
  /// looks like - so a screen must pair this with [accelerometerError] rather
  /// than reading null as "no crash yet".
  ImpactSample? get latestAccelerometer => _latestAccelerometer;

  /// The newest gyroscope reading, for the live readout.
  RotationSample? get latestRotation => detector.latestRotation;

  /// The most recently detected impact, or null when none has been detected.
  DetectedImpact? get latestImpact => _latestImpact;

  /// How many impacts have been detected since monitoring began.
  int get impactCount => detector.impactCount;

  /// What the detector is doing.
  DetectionState get state => detector.state;

  /// Whether the sensors are being read.
  bool get isMonitoring => state.isRunning;

  /// Why the accelerometer could not be read, or null.
  ///
  /// A set value means detection is impossible on this device, which the screen
  /// must say plainly - a detector that is silently not watching looks exactly
  /// like one that has seen nothing, and those are very different facts in a
  /// safety app.
  String? get accelerometerError => _accelerometerError;

  /// Why the gyroscope could not be read, or null.
  ///
  /// Non-blocking: the gyroscope is recorded and reported, never classified on,
  /// so losing it degrades the record rather than the detection.
  String? get gyroscopeError => _gyroscopeError;

  /// The GPS fix an impact would carry, or null when there is none.
  LocationSample? get locationFix => locationTracker.latestFix;

  /// The speed an impact would be scored against, in km/h, or null.
  double? get currentSpeedKmh => locationTracker.latestSpeedKmh;

  /// Starts reading the sensors and polling for location.
  ///
  /// Idempotent twice over: a start while already monitoring does nothing, and a
  /// start after a stop cancels any subscription left over before making a new
  /// one. That second guard is the important one - two live subscriptions would
  /// feed every sample to the detector twice, which does not merely double the
  /// readout, it double-counts impacts.
  Future<void> start() async {
    if (isMonitoring) {
      return;
    }

    _cancelSubscriptions();

    final int generation = ++_sessionGeneration;

    _accelerometerError = null;
    _gyroscopeError = null;
    _lastReadoutAt = null;
    detector.start();

    _accelerometerSubscription = _subscribeAccelerometer(generation);
    _gyroscopeSubscription = _subscribeGyroscope(generation);
    locationTracker.start();

    _notify();
  }

  /// Stops reading the sensors, cancelling anything in flight.
  ///
  /// The last impact and the running count survive: the driver switching
  /// monitoring off should not erase the record of what it already found.
  Future<void> stop() async {
    if (!isMonitoring) {
      return;
    }

    // Bumped before the subscriptions are detached: any event already queued
    // from the outgoing subscriptions then finds a generation mismatch and is
    // dropped, rather than being counted against a session that has ended.
    _sessionGeneration++;
    detector.stop();
    _postImpactTimer?.cancel();
    _postImpactTimer = null;
    locationTracker.stop();

    _cancelSubscriptions();

    _notify();
  }

  /// Detaches both subscriptions, without waiting on their cancel futures.
  ///
  /// The detach takes effect synchronously: `cancel()` marks the subscription
  /// cancelled and removes its listener before it returns, so from this call
  /// onwards no sample can be delivered. What its future reports is the cleanup
  /// that follows, and for the broadcast streams a [MotionSource] hands back
  /// there is none left to do.
  ///
  /// Waiting on that future is not merely unnecessary, it breaks the path this
  /// code has to work on. In a widget test the app runs inside the binding's
  /// fake-async zone, and awaiting a broadcast subscription's cancel there
  /// stops the zone delivering anything further: [stop] never resumes and every
  /// later `pump()` stalls with it. The teardown must not depend on a
  /// completion the app has no use for - [_sessionGeneration] and the detector
  /// being stopped are what actually keep a stale sample out, and both are
  /// already in place by the time this runs.
  ///
  /// Cancelling a null or already-cancelled subscription is safe, so this is
  /// callable from any state.
  void _cancelSubscriptions() {
    unawaited(_accelerometerSubscription?.cancel());
    _accelerometerSubscription = null;
    unawaited(_gyroscopeSubscription?.cancel());
    _gyroscopeSubscription = null;
  }

  /// Forgets the last impact so the screen can be cleared.
  ///
  /// The detector's [impactCount] is deliberately left alone: it is a tally of
  /// what happened, not a view state, and resetting it would hide detections.
  void clearLastImpact() {
    _latestImpact = null;
    _notify();
  }

  /// Feeds one accelerometer reading in.
  ///
  /// Public because the monitoring screen's simulation buttons use it, and
  /// because it is the same entry point the real stream takes - a simulated
  /// sample runs through the detector's real thresholds, free-fall accumulation
  /// and cooldown rather than short-circuiting any of them.
  void submitAccelerometerSample(
    ImpactSample sample, {
    bool isSimulated = false,
  }) {
    _latestAccelerometer = sample;

    final DetectedImpact? impact = detector.acceptImpactSample(
      sample,
      isSimulated: isSimulated,
    );

    if (impact != null) {
      _handleImpact(impact);
      return;
    }

    _notifyReadout();
  }

  /// Feeds a whole simulated event in, marked as a test.
  ///
  /// The single entry point the monitoring screen's test buttons use. The mark
  /// is applied here rather than by each caller because the confirmation flow
  /// refuses to raise a real alert for a simulated impact - a caller that
  /// forgot the flag would turn a test button into an ambulance call.
  ///
  /// Rotation goes first so the impact record carries a gyroscope reading,
  /// which is the order a real event produces them in: the free-fall has to be
  /// seen before the spike it explains.
  void submitSimulatedMotion(SimulatedMotion motion) {
    submitRotationSample(motion.rotationSample);

    for (final ImpactSample sample in motion.accelerometerSamples) {
      submitAccelerometerSample(sample, isSimulated: true);
    }
  }

  /// Feeds one gyroscope reading in.
  ///
  /// The detector holds it so the next impact carries the latest rotation. It
  /// is not an input to any decision - see `RotationSample`.
  void submitRotationSample(RotationSample sample) {
    detector.observeRotation(sample);
    _notifyReadout();
  }

  /// Takes a GPS fix now, outside the polling cadence.
  ///
  /// Offered so the screen can say "find me" without waiting up to a full poll
  /// interval. Failures are silent by design; see [ImpactLocationTracker].
  ///
  /// Listeners are told once it finishes, because the fix it takes is what the
  /// screen's speed and coordinate rows display. Without that notification the
  /// request succeeds and the screen goes on showing "No GPS fix yet." until
  /// some unrelated sensor reading happens to repaint it - which, with the
  /// sensors quiet, is never.
  Future<void> refreshLocation() async {
    await locationTracker.refresh();

    // The fix itself is attached by [_onFixTaken], which the tracker calls from
    // whichever path obtained it. All this has to do is repaint.
    _notify();
  }

  /// Waits for a fix, retrying once, for a caller that needs a position *now*.
  ///
  /// [refreshLocation] joins whatever attempt is already in flight, which is
  /// right for the "find me" button but not sufficient for the confirmation
  /// flow: by the time the driver presses NEED HELP that earlier attempt may
  /// already have failed, and joining a finished failure returns immediately
  /// with nothing. This asks the tracker for a fresh attempt when the joined one
  /// produced no fix, so a position that became available during the countdown
  /// is actually picked up rather than missed.
  ///
  /// Always completes: a device with no GPS simply uses its attempts up. The
  /// caller still bounds the whole wait, because one attempt can take up to
  /// `AppConfig.locationFixTimeout`.
  Future<void> awaitLocation({int attempts = 2}) async {
    await locationTracker.waitForFix(attempts: attempts);

    // Any fix obtained is attached by [_onFixTaken]; this is only the repaint.
    _notify();
  }

  /// Gives the current impact a fix it was recorded without.
  ///
  /// Called by `ImpactLocationTracker` for every fix it stores - the poll, an
  /// explicit refresh, and the post-impact sample - which is the whole point of
  /// routing them through one callback. Attaching only on the explicit refresh
  /// left the common case broken: a fix arriving from the background poll never
  /// reached the impact, so an accident detected before GPS locked stayed
  /// unreportable even after a position was known.
  void _onFixTaken() {
    if (_isDisposed) {
      return;
    }

    final DetectedImpact? impact = _latestImpact;

    if (impact == null || impact.hasLocation) {
      // Nothing recorded yet, or it already carries the moment-of-impact
      // position - which is more accurate than anything taken later, because
      // this one describes where the phone has since been moved to.
      return;
    }

    _latestImpact = impact.withLocationContext(
      location: locationTracker.latestFix,
      // The speed is deliberately not revived: it is a *pre-impact* reading,
      // and the tracker's current speed is whatever the phone is doing now.
      // Keeping the old null keeps the false-positive score honest.
      preImpactSpeedKmh: impact.preImpactSpeedKmh,
    );

    _notify();
  }

  /// Attaches the GPS context and schedules the post-impact speed.
  ///
  /// This is where a detection stops. Nothing is sent anywhere - the record is
  /// held for the screen and for the reporting phase that will eventually carry
  /// it to the backend.
  void _handleImpact(DetectedImpact impact) {
    _latestImpact = impact.withLocationContext(
      location: locationTracker.latestFix,
      preImpactSpeedKmh: locationTracker.latestSpeedKmh,
    );

    _schedulePostImpactSpeed();
    _notify();
  }

  /// Samples the speed a few seconds after the impact.
  ///
  /// The delay is not decoration: a speed read immediately after an impact is
  /// the pre-impact speed, and the point of this signal is to see the drop that
  /// a real crash causes. See [AppConfig.postImpactSpeedWindow].
  void _schedulePostImpactSpeed() {
    _postImpactTimer?.cancel();
    _postImpactTimer = Timer(
      AppConfig.postImpactSpeedWindow,
      () => unawaited(_capturePostImpactSpeed()),
    );
  }

  /// Reads the post-impact speed and folds it into the record.
  Future<void> _capturePostImpactSpeed() async {
    final DetectedImpact? impact = _latestImpact;

    if (impact == null) {
      return;
    }

    final double? postImpactSpeedKmh = await locationTracker.speedAfterImpact();

    if (_isDisposed) {
      return;
    }

    // A second impact could have been accepted while the fix was being taken;
    // annotating the wrong record would give the new impact an old speed.
    if (!identical(_latestImpact, impact)) {
      return;
    }

    _latestImpact = impact.withPostImpactSpeed(postImpactSpeedKmh);
    _notify();
  }

  /// Subscribes to the accelerometer, converting a failure to state.
  ///
  /// Both the synchronous throw and the stream error are routed to the same
  /// place, because a plugin with no implementation fails in whichever way it
  /// happens to fail and neither is actionable by the driver.
  StreamSubscription<ImpactSample>? _subscribeAccelerometer(int generation) {
    try {
      return motionSource.accelerometerSamples().listen((ImpactSample sample) {
        // Dropped when it belongs to a session that has already stopped: a
        // cancel does not retract the events already queued for delivery.
        if (generation != _sessionGeneration) {
          return;
        }
        submitAccelerometerSample(sample);
      }, onError: (Object error) => _setAccelerometerError(generation, error));
    } catch (error) {
      _setAccelerometerError(generation, error);
      return null;
    }
  }

  /// Subscribes to the gyroscope, on the same terms as the accelerometer.
  StreamSubscription<RotationSample>? _subscribeGyroscope(int generation) {
    try {
      return motionSource.gyroscopeSamples().listen((RotationSample sample) {
        if (generation != _sessionGeneration) {
          return;
        }
        submitRotationSample(sample);
      }, onError: (Object error) => _setGyroscopeError(generation, error));
    } catch (error) {
      _setGyroscopeError(generation, error);
      return null;
    }
  }

  /// Records that the accelerometer failed, for the session that was watching.
  ///
  /// Ignored for a stale session: a stream that errors just as it is being
  /// cancelled must not put an error on a detector that has since restarted
  /// cleanly, which would report a working device as broken.
  void _setAccelerometerError(int generation, Object error) {
    if (generation != _sessionGeneration) {
      return;
    }

    _accelerometerError = _messageFor(
      error,
      'The accelerometer stopped reporting, so impacts cannot be detected on '
      'this device.',
    );
    _notify();
  }

  void _setGyroscopeError(int generation, Object error) {
    if (generation != _sessionGeneration) {
      return;
    }

    _gyroscopeError = _messageFor(
      error,
      'The gyroscope stopped reporting. Impacts are still detected, but the '
      'rotation reading will be missing.',
    );
    _notify();
  }

  /// Prefers the adapter's own wording, which names the missing sensor.
  String _messageFor(Object error, String fallback) =>
      error is MotionUnavailableException ? error.message : fallback;

  /// Notifies the screen, unless it was told very recently.
  ///
  /// A 50 Hz sensor would otherwise rebuild the widget tree fifty times a
  /// second, which is wasted work for a display a human reads in seconds. The
  /// detector is unaffected: it consumed every sample regardless of when the
  /// screen last repainted.
  ///
  /// A clock that has not advanced is let through rather than throttled, so a
  /// test that submits samples without advancing wall time still sees its
  /// updates. On a device the clock always advances, so the throttle bites.
  void _notifyReadout() {
    final DateTime now = DateTime.now();
    final DateTime? last = _lastReadoutAt;

    if (last != null) {
      final Duration elapsed = now.difference(last);

      if (elapsed > Duration.zero &&
          elapsed < AppConfig.sensorReadoutInterval) {
        return;
      }
    }

    _lastReadoutAt = now;
    _notify();
  }

  /// Notifies unless disposed.
  ///
  /// Guarded because a post-impact speed can arrive after the screen has gone;
  /// notifying a disposed notifier throws.
  void _notify() {
    if (_isDisposed) {
      return;
    }

    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _postImpactTimer?.cancel();
    _cancelSubscriptions();
    locationTracker.dispose();
    super.dispose();
  }
}
