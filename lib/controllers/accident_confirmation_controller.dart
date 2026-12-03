import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/accident_alert_result.dart';
import '../models/accident_response_result.dart';
import '../models/confirmation_outcome.dart';
import '../models/confirmation_phase.dart';
import '../models/detected_impact.dart';
import '../models/driver_response.dart';
import '../sensors/alert_audio.dart';
import '../services/accident_alert_service.dart';
import '../services/accident_detection_service.dart';
import '../services/accident_response_service.dart';
import '../services/confirmed_accident_trigger.dart';
import '../utils/app_config.dart';

/// Runs one "Are you OK?" flow: the countdown, the alarm, the driver's answer,
/// and the report that answer implies.
///
/// This is the missing link of Phase 5.2. Until it existed, a detected impact
/// only lit up a card and armed a manual send button - nothing asked the driver
/// whether they were hurt, which is the one thing the product is for.
///
/// The rules it enforces, in the order they matter:
///
/// * **One flow, one accident.** [begin] pins the impact it is asking about.
///   A second impact arriving mid-countdown does not replace it: the driver is
///   answering about the crash they just had, and re-targeting the question
///   would file the wrong accident.
/// * **One answer, once.** [confirmOk] and [confirmNeedHelp] both go through
///   [_resolve], which refuses a second call. A double tap on NEED HELP, or a
///   tap that lands on the same frame as the countdown expiring, cannot file
///   two reports - and the service behind it carries an idempotency key as a
///   second line of defence.
/// * **I'M OK sends nothing.** Cancelling means the accident is never reported,
///   so no row is created, no contact is messaged and no ambulance is called.
///   That is the whole point of offering the button.
/// * **NEED HELP and expiry report the accident.** Both go through the existing
///   `AccidentAlertService`, which makes exactly one request and never retries.
/// * **A test run never reaches the network.** A simulated impact short-circuits
///   before the service calls, so a rehearsal cannot place an ambulance call.
/// * **GPS never blocks the question.** The screen appears immediately with
///   whatever fix is in hand, and a fix that arrives during the countdown is
///   folded into the record before it is sent - see [_enrichedImpact]. A missing
///   fix is not a reason to delay asking.
///
/// Audio is best-effort throughout, and every exit from the flow stops it.
class AccidentConfirmationController extends ChangeNotifier {
  /// The collaborators are injected so every branch is testable without a real
  /// crash, a real speaker or a real server.
  ///
  /// [detection] supplies the live impact and the GPS refresh; [trigger] is
  /// acknowledged once the flow is finished so the manual report panel stops
  /// offering the same accident. The durations default to `AppConfig` and exist
  /// as parameters so a test does not wait thirty real seconds.
  AccidentConfirmationController({
    required this.detection,
    required this.alertService,
    required this.driverId,
    required this.audio,
    this.responseService,
    this.trigger,
    Duration? totalDuration,
    Duration? tickInterval,
    Duration? voiceInterval,
    int? maxVoicePrompts,
    Duration? locationGrace,
  }) : totalDuration = totalDuration ?? AppConfig.confirmationTimeout,
       _tickInterval = tickInterval ?? AppConfig.confirmationTickInterval,
       _voiceInterval = voiceInterval ?? AppConfig.voicePromptInterval,
       _maxVoicePrompts = maxVoicePrompts ?? AppConfig.voicePromptMaxRepeats,
       _locationGrace = locationGrace ?? AppConfig.confirmationLocationGrace;

  /// Watched for the live record and used to refresh the GPS fix.
  final AccidentDetectionService detection;

  /// The one place a report is sent from.
  final AccidentAlertService alertService;

  /// Sent the driver's answer when the report comes back still asking.
  ///
  /// Optional: without it the flow still reports, it just cannot answer the
  /// server's follow-up prompt. The monitor screen supplies one.
  final AccidentResponseService? responseService;

  /// Acknowledged when the flow ends, so the same accident is not offered for a
  /// second manual report afterwards.
  final ConfirmedAccidentTrigger? trigger;

  /// Primary key of the signed-in driver. Comes from the session, so a report
  /// can only ever be filed for the driver the screen was built for.
  final int driverId;

  /// The sounds. Silent for simulated flows, and a fake in every test.
  final AlertAudio audio;

  /// How long the driver has to answer.
  final Duration totalDuration;

  final Duration _tickInterval;
  final Duration _voiceInterval;
  final int _maxVoicePrompts;

  /// How long NEED HELP waits for a fix the impact was recorded without.
  ///
  /// Injectable so a test proves the wait happens without spending real seconds.
  /// Bounded because a driver who has just asked for help must not be left
  /// watching a spinner while the alarm is already silent.
  final Duration _locationGrace;

  Timer? _ticker;

  ConfirmationPhase _phase = ConfirmationPhase.idle;
  ConfirmationAnswer _answer = ConfirmationAnswer.none;
  DetectedImpact? _impact;
  ConfirmationOutcome? _outcome;
  Duration _remaining = Duration.zero;
  int _voicePromptsSpoken = 0;
  bool _isDisposed = false;

  /// What the flow is doing now.
  ConfirmationPhase get phase => _phase;

  /// What the driver answered, or [ConfirmationAnswer.none] while asking.
  ConfirmationAnswer get answer => _answer;

  /// The impact being asked about, or null when no flow is running.
  DetectedImpact? get impact => _impact;

  /// The finished result, or null until the flow resolves.
  ConfirmationOutcome? get outcome => _outcome;

  /// Whether a question is on screen right now.
  bool get isAsking => _phase.isAsking;

  /// Whether the flow has finished and can be dismissed.
  bool get isResolved => _phase == ConfirmationPhase.resolved;

  /// Whether the answer is being sent. The screen disables both buttons here.
  bool get isSubmitting => _phase == ConfirmationPhase.submitting;

  /// Whether this flow came from a test button.
  bool get isSimulated => _impact?.isSimulated ?? false;

  /// Time left on the countdown.
  Duration get remaining => _remaining;

  /// Whole seconds left, for the big number on screen.
  ///
  /// Rounded up, so a countdown started at 30 s shows 30 rather than 29 for its
  /// first frame, and shows 1 until it actually reaches zero.
  int get remainingSeconds => _remaining.inMilliseconds <= 0
      ? 0
      : (_remaining.inMilliseconds / 1000).ceil();

  /// How much of the window is left, 1.0 down to 0.0, for a progress ring.
  double get remainingFraction {
    final int total = totalDuration.inMilliseconds;
    if (total <= 0) {
      return 0;
    }
    final double fraction = _remaining.inMilliseconds / total;
    return fraction.clamp(0, 1).toDouble();
  }

  /// Opens the flow for [impact] and starts the countdown, alarm and prompt.
  ///
  /// Ignored while a flow is already asking, so a second impact cannot retarget
  /// a question the driver is midway through answering. A resolved flow may be
  /// replaced by a new one - the next crash deserves its own prompt.
  void begin(DetectedImpact impact) {
    if (isAsking || isSubmitting) {
      return;
    }

    _impact = impact;
    _answer = ConfirmationAnswer.none;
    _outcome = null;
    _phase = ConfirmationPhase.asking;
    _remaining = totalDuration;
    _voicePromptsSpoken = 0;

    _startAudio();
    _startTicker();

    // Asked for, not awaited. A crash detected before the first fix would
    // otherwise hold the question back for up to the fix timeout, and the driver
    // needs to be asked now; a fix that lands during the countdown is picked up
    // by _enrichedImpact before anything is sent.
    unawaited(detection.refreshLocation());

    _notify();
  }

  /// Records I'M OK and cancels the alert.
  Future<void> confirmOk() => _resolve(ConfirmationAnswer.ok);

  /// Records NEED HELP and reports the accident.
  Future<void> confirmNeedHelp() => _resolve(ConfirmationAnswer.needHelp);

  /// Runs the countdown forward by one tick.
  ///
  /// Public so a test can drive the clock deterministically instead of waiting
  /// real seconds; the screen never calls it, because the controller's own timer
  /// does.
  void tick() {
    if (!isAsking) {
      return;
    }

    final Duration next = _remaining - _tickInterval;
    _remaining = next.isNegative ? Duration.zero : next;

    _maybeSpeakAgain();

    if (_remaining <= Duration.zero) {
      unawaited(_resolve(ConfirmationAnswer.timeout));
      return;
    }

    _notify();
  }

  /// Clears a finished flow.
  ///
  /// Does not reopen anything: a dismissed flow stays dismissed, and the next
  /// accident produces a new one through [begin].
  void dismiss() {
    if (!isResolved) {
      return;
    }

    _clear();
    _notify();
  }

  /// Stops the timers and any sound, and forgets the flow.
  ///
  /// Called on sign-out, when monitoring stops, and when the screen goes away.
  /// Sound is the important part: an alarm left running after sign-out would keep
  /// shouting at a driver who is no longer signed in.
  void cancel() {
    _clear();
    _notify();
  }

  /// Silences the alarm and speech while leaving the countdown running.
  ///
  /// Used when the app goes to the background: the driver still needs the window
  /// to answer when they come back, but an alarm ringing from inside a pocket
  /// helps nobody and would flatten the battery. [resumeAudio] puts it back.
  void suspendAudio() {
    if (!isAsking) {
      return;
    }

    _stopAudio();
  }

  /// Restarts the alarm and says the prompt again, after [suspendAudio].
  ///
  /// Deliberately says the question again rather than resuming mid-sentence: the
  /// driver has just looked at their phone, and the prompt is what they need.
  void resumeAudio() {
    if (!isAsking || isSimulated) {
      return;
    }

    unawaited(audio.startAlarm());
    unawaited(audio.speak(AlertAudio.spokenPrompt));
  }

  /// Records [answer] and performs what it implies, at most once.
  Future<void> _resolve(ConfirmationAnswer answer) async {
    final DetectedImpact? impact = _impact;

    // The duplicate guard. Everything below can send a report, which can place
    // an ambulance call, so it may happen once per flow and no more.
    if (impact == null ||
        _phase == ConfirmationPhase.submitting ||
        _phase == ConfirmationPhase.resolved) {
      return;
    }

    _answer = answer;
    _phase = ConfirmationPhase.submitting;
    _ticker?.cancel();
    _ticker = null;
    _stopAudio();
    _notify();

    AccidentAlertResult? reportResult;
    AccidentResponseResult? responseResult;

    if (answer.requestsHelp) {
      DetectedImpact reportable = _enrichedImpact(impact);

      // A crash detected before the first GPS lock is the normal case, not an
      // edge case: the question must appear at once rather than wait for a fix,
      // so the record may still have no position when the driver answers. One
      // bounded attempt to pick up a fix that arrived during the countdown is
      // what makes that accident reportable instead of refused by the server.
      if (!reportable.isSimulated && !reportable.hasLocation) {
        reportable = await _impactWithLateFix(reportable);
      }

      if (!reportable.isSimulated) {
        reportResult = await alertService.report(
          driverId: driverId,
          impact: reportable,
        );
        responseResult = await _answerServerPrompt(reportResult);
      }
    }

    // Either way the accident is done as far as this app is concerned: an
    // accepted report has been answered, and a cancelled one was never sent.
    // Acknowledging here is what stops the manual panel offering the same
    // accident for a second, uncoordinated send.
    trigger?.acknowledgePendingImpact();

    _outcome = ConfirmationOutcome(
      answer: answer,
      impact: impact,
      reportResult: reportResult,
      responseResult: responseResult,
      isSimulated: impact.isSimulated,
    );
    _phase = ConfirmationPhase.resolved;

    _notify();
  }

  /// The version of [impact] to send, with any GPS fix that arrived meanwhile.
  ///
  /// The detection service republishes the record as it is enriched - first with
  /// the fix in force at the moment of impact, then with the post-impact speed.
  /// Those are new objects but the same crash, recognised by an unchanged
  /// `detectedAt`, so adopting the newer record is safe and is what lets a
  /// countdown that started without a fix still produce a reportable accident.
  ///
  /// Falls back to [impact] whenever the newer record is a different crash, so a
  /// second impact during the countdown can never have its coordinates attached
  /// to the first one's report.
  DetectedImpact _enrichedImpact(DetectedImpact impact) {
    final DetectedImpact? latest = detection.latestImpact;

    if (latest == null || latest.detectedAt != impact.detectedAt) {
      return impact;
    }

    return latest;
  }

  /// Gives a fix that arrived during the countdown one bounded chance to land.
  ///
  /// [begin] already asked for a fix, and that request may have been merged into
  /// a failing attempt the poll started earlier - which is exactly what the
  /// tracker's retry exists for. This waits for that retry, but never longer than
  /// [_locationGrace]: an alert that never leaves the phone because it is waiting
  /// for a coordinate is worse than one without coordinates.
  ///
  /// Never adopts a different crash: whatever comes back is passed through
  /// [_enrichedImpact], so the `detectedAt` guard still applies and a second
  /// impact during the countdown cannot donate its position to the first one.
  Future<DetectedImpact> _impactWithLateFix(DetectedImpact impact) async {
    try {
      await detection.awaitLocation().timeout(_locationGrace);
    } catch (_) {
      // No fix, no permission, or a fix slower than the grace period. All three
      // end the same way: report what is known and let the server decide.
    }

    if (_isDisposed) {
      return impact;
    }

    return _enrichedImpact(impact);
  }

  /// Answers the server's own "Are you OK?" prompt, when the report left one
  /// open.
  ///
  /// Needed because the backend can answer a report with `CONFIRMING`, in which
  /// case it is holding the accident and waiting for the driver. Sending the
  /// answer twice is not a risk here - the server ignores an answer for an
  /// accident that has left `CONFIRMING` - but the client still sends it once,
  /// because what the driver actually said should be recorded once.
  Future<AccidentResponseResult?> _answerServerPrompt(
    AccidentAlertResult reportResult,
  ) async {
    final AccidentResponseService? service = responseService;
    final int? accidentId = reportResult.accident?.id;

    if (service == null ||
        accidentId == null ||
        !reportResult.awaitsDriverResponse) {
      return null;
    }

    return service.respond(
      accidentId: accidentId,
      response: _driverResponseFor(_answer),
    );
  }

  /// Maps the flow's answer onto the backend's `DriverResponse` enum.
  ///
  /// I'M OK maps to [DriverResponse.ok] even though it never reports: the
  /// mapping is total so a future path that does report on OK cannot silently
  /// send the wrong word.
  static DriverResponse _driverResponseFor(ConfirmationAnswer answer) =>
      switch (answer) {
        ConfirmationAnswer.ok => DriverResponse.ok,
        ConfirmationAnswer.needHelp => DriverResponse.needHelp,
        ConfirmationAnswer.timeout => DriverResponse.timeout,
        ConfirmationAnswer.none => DriverResponse.timeout,
      };

  /// Starts the alarm and says the prompt once.
  void _startAudio() {
    if (isSimulated) {
      // The app's safe mode. A test button must not make noise, and must not
      // depend on a TTS engine being present on the machine running the tests.
      return;
    }

    unawaited(audio.startAlarm());
    unawaited(audio.speak(AlertAudio.spokenPrompt));
    _voicePromptsSpoken = 1;
  }

  /// Repeats the spoken prompt on the configured cadence, up to the limit.
  ///
  /// Repeating it is the requirement - a driver may have been looking away, or
  /// may not have registered the first sentence - but shouting it forever would
  /// be worse than saying nothing, so the count is capped.
  void _maybeSpeakAgain() {
    if (isSimulated || _voicePromptsSpoken >= _maxVoicePrompts) {
      return;
    }

    if (_voiceInterval.inMilliseconds <= 0) {
      return;
    }

    final Duration elapsed = totalDuration - _remaining;
    final int due = elapsed.inMilliseconds ~/ _voiceInterval.inMilliseconds;

    if (due < _voicePromptsSpoken) {
      return;
    }

    _voicePromptsSpoken++;
    unawaited(audio.speak(AlertAudio.spokenPrompt));
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(_tickInterval, (_) => tick());
  }

  void _stopAudio() => unawaited(audio.stop());

  /// Stops everything and returns to [ConfirmationPhase.idle].
  void _clear() {
    _ticker?.cancel();
    _ticker = null;
    _stopAudio();

    _phase = ConfirmationPhase.idle;
    _answer = ConfirmationAnswer.none;
    _impact = null;
    _outcome = null;
    _remaining = Duration.zero;
    _voicePromptsSpoken = 0;
  }

  void _notify() {
    if (_isDisposed) {
      return;
    }

    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _ticker?.cancel();
    _ticker = null;
    _stopAudio();
    super.dispose();
  }
}
