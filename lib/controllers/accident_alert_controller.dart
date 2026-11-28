import 'package:flutter/foundation.dart';

import '../models/accident_alert_result.dart';
import '../models/detected_impact.dart';
import '../models/recorded_accident.dart';
import '../services/accident_alert_service.dart';
import '../services/confirmed_accident_trigger.dart';

/// Drives one report of one accident, and refuses to send it twice.
///
/// This is the screen-facing half of the reporting phase. It owns the single
/// irreversible action the app has - sending an accident to the backend, which
/// can dispatch an ambulance - and it exists to make that action happen **at
/// most once per accident**.
///
/// The rules it enforces, and why each one matters:
///
/// * **One send per impact.** [reportPendingAccident] checks the impact it is
///   about to send against the last one it sent - by the moment of detection,
///   so enrichment cannot disguise the same crash - and returns without calling
///   the service again if they are the same. A double tap on the report button,
///   or a rebuild that calls back in, cannot place a second accident row or a
///   second ambulance call.
/// * **No automatic retry.** Nothing in this class repeats a call. When the
///   outcome is [AccidentAlertOutcome.unknown] - a 5xx, a timeout, an
///   unreachable server - the controller records that and stops. It does not
///   resend, and it does not leave the button armed so a stray tap does.
///   ANALYSIS.md finding F1 is the reason: a 5xx can sit on top of a committed
///   accident and a placed call, so a retry can duplicate both.
/// * **Acknowledge whatever happens.** Every attempt, whatever came back,
///   acknowledges the impact on the [trigger], so the screen stops offering to
///   report it. Leaving it offered after an unknown outcome is the automatic
///   retry by another name.
///
/// It is a [ChangeNotifier] so the screen can render [isSending], [lastResult]
/// and the last accepted accident without holding the state itself.
class AccidentAlertController extends ChangeNotifier {
  /// [service] sends, [trigger] says when there is an accident worth sending,
  /// and [driverId] is the signed-in driver the report is filed against.
  ///
  /// [driverId] comes from the session rather than the screen, so the controller
  /// can only ever file an accident for the driver it was built for.
  AccidentAlertController({
    required this.service,
    required this.trigger,
    required this.driverId,
  }) {
    trigger.addListener(_onTriggerChanged);
  }

  /// The one place a report is sent from.
  final AccidentAlertService service;

  /// Says when a detected impact has become a reportable accident.
  final ConfirmedAccidentTrigger trigger;

  /// Primary key of the signed-in driver.
  final int driverId;

  /// The impact last sent. Compared by [DetectedImpact.detectedAt] - see
  /// [_hasSent] - so the same crash is never reported twice, even after the
  /// detection service has rebuilt the record with later enrichment.
  DetectedImpact? _lastSentImpact;

  bool _isSending = false;
  bool _isDisposed = false;
  AccidentAlertResult? _lastResult;

  /// Whether a report is in flight.
  ///
  /// The screen disables its report button on this rather than on
  /// [hasReported], so two quick taps cannot both get through before the first
  /// has set [lastSentImpact].
  bool get isSending => _isSending;

  /// The outcome of the last attempt, or null if none has been made.
  ///
  /// Kept so the screen can keep showing what happened - especially the unknown
  /// outcome, which the driver needs to see rather than have scroll away.
  AccidentAlertResult? get lastResult => _lastResult;

  /// The accident the backend returned for the last accepted report, if any.
  RecordedAccident? get lastAcceptedAccident => _lastResult?.accident;

  /// Whether there is currently an accident the driver may report.
  ///
  /// False once the pending impact has been reported, and false while a send is
  /// in flight - so this and [isSending] together gate the button.
  bool get canReport =>
      !_isSending && trigger.hasPendingAccident && !_hasSentPendingImpact;

  /// Why the pending accident cannot be reported, or null when it can.
  ///
  /// Passes the trigger's own reason through, and adds the one this controller
  /// knows about: an accident that has already been sent is not a failure, it is
  /// simply done, and saying so is better than a disabled button with no
  /// explanation.
  String? get blockingReason {
    if (_hasSentPendingImpact) {
      return 'This accident has already been reported. It is not sent again, '
          'because a second report could place a second ambulance call.';
    }

    return trigger.blockingReason;
  }

  /// Reports the pending accident, once.
  ///
  /// Returns the result when a request was made, or null when nothing was sent -
  /// because there was nothing pending, a send was already in flight, or this
  /// exact impact had already been sent. The caller does not have to distinguish
  /// those to render the outcome: [lastResult] carries it.
  ///
  /// Makes at most one HTTP request. There is no retry here and there is
  /// deliberately no way to ask for one: a caller that wants to try again after
  /// an [AccidentAlertOutcome.unknown] outcome would have to go through the same
  /// guard, which refuses, and through a fresh driver decision.
  Future<AccidentAlertResult?> reportPendingAccident() async {
    if (_isSending) {
      return null;
    }

    final DetectedImpact? impact = trigger.pendingImpact;

    if (impact == null || _hasSent(impact)) {
      return null;
    }

    if (!trigger.canReportPendingAccident) {
      // Cannot be sent - no GPS fix - but it is still acknowledged so the
      // screen does not keep offering an action it cannot complete.
      trigger.acknowledgePendingImpact();
      return null;
    }

    _isSending = true;
    _lastSentImpact = impact;
    _notify();

    final AccidentAlertResult result = await service.report(
      driverId: driverId,
      impact: impact,
    );

    _lastResult = result;
    _isSending = false;

    // Whatever happened, this impact is done. Acknowledging after an unknown
    // outcome is what stops the same crash being offered again, which is the
    // only way an automatic second send could still happen.
    trigger.acknowledgePendingImpact();
    _notify();

    return result;
  }

  /// Clears the last outcome from the screen.
  ///
  /// Does not re-arm the report button for an already-sent accident: the record
  /// is cleared, not the fact that it was sent. Used when the driver moves on.
  void clearLastResult() {
    if (_lastResult == null) {
      return;
    }

    _lastResult = null;
    _notify();
  }

  /// Whether the impact the detector is currently holding has already been
  /// sent.
  ///
  /// Read from the detection service's latest impact rather than from
  /// [ConfirmedAccidentTrigger.pendingImpact], and the difference is the whole
  /// point. A successful send acknowledges the impact on the trigger, which
  /// makes it stop being *pending* - so a check against the pending impact
  /// would report "nothing here" the instant an accident had in fact just been
  /// reported. The detection service keeps holding the record until the driver
  /// clears it, so this asks the honest question: was the accident on screen
  /// the one already sent?
  bool get _hasSentPendingImpact {
    final DetectedImpact? impact = trigger.detection.latestImpact;
    return impact != null && _hasSent(impact);
  }

  /// Whether [impact] is the accident already sent.
  ///
  /// Compared by the moment of detection rather than by object identity, and
  /// that is deliberate. `AccidentDetectionService` re-publishes an impact as it
  /// is enriched - once with the location context and again when the post-impact
  /// speed arrives - and each of those is a *new* object. Identity would read
  /// the enriched record as a fresh accident and offer it to be reported a
  /// second time; `detectedAt` is carried unchanged through both enrichments, so
  /// it names the one crash however many times the record is rebuilt. The
  /// detector ignores impacts inside `AppConfig.impactCooldown`, so two distinct
  /// accidents can never share a `detectedAt`.
  bool _hasSent(DetectedImpact impact) =>
      impact.detectedAt == _lastSentImpact?.detectedAt;

  void _onTriggerChanged() => _notify();

  void _notify() {
    if (_isDisposed) {
      return;
    }

    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    trigger.removeListener(_onTriggerChanged);
    super.dispose();
  }
}
