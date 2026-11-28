import 'package:flutter/foundation.dart';

import '../models/detected_impact.dart';
import 'accident_detection_service.dart';

/// Decides when a detected impact has become a *confirmed* accident worth
/// reporting.
///
/// This is the bridge between the two halves of the app that are deliberately
/// kept apart. `AccidentDetectionService` finds impacts and, by design, has no
/// HTTP client and no route to the backend - it cannot send anything even by
/// mistake. `AccidentAlertService` can send, but only when told to. Something
/// has to decide that an impact is now worth sending, and that decision is this
/// class.
///
/// It is a [ChangeNotifier] that watches the detection service and answers one
/// question: *is there an impact that has not yet been put to the driver as an
/// accident?* The answer is yes as soon as the detector accepts an impact, and
/// no once that impact has been acknowledged - either because a report was sent
/// for it, or because the driver cleared it.
///
/// Two deliberate choices:
///
/// * The trigger never reports anything itself. It only says an impact is
///   pending. Sending is a single, irreversible action
///   (`AccidentAlertController`), kept in one place so it cannot be triggered
///   from two.
/// * The trigger distinguishes "cannot report this yet" from "may report". An
///   impact with no GPS fix is pending but not reportable, because the backend
///   requires coordinates and would reject the request. [blockingReason] says
///   which of those it is, so the screen can explain rather than silently do
///   nothing.
///
/// Acknowledgement is by identity, not by comparing timestamps: the detection
/// service re-publishes the same impact as it is enriched with location and then
/// with the post-impact speed, and all of those are the same accident. Treating
/// each as a fresh one would offer to report the same crash three times.
class ConfirmedAccidentTrigger extends ChangeNotifier {
  /// [detection] is watched; every change it reports is re-examined here.
  ConfirmedAccidentTrigger({required this.detection}) {
    detection.addListener(_onDetectionChanged);
  }

  /// The detection service whose latest impact is being watched.
  final AccidentDetectionService detection;

  /// The impact last acknowledged as handled, if any.
  ///
  /// Compared by identity against `detection.latestImpact`. An impact is a new
  /// accident only when it is a different object from the one acknowledged -
  /// enrichment produces new objects, and a genuinely new impact is always a new
  /// object too, so this cannot confuse the two.
  DetectedImpact? _acknowledged;

  bool _isDisposed = false;

  /// The impact awaiting a decision, or null when there is none.
  ///
  /// Re-read from the detection service rather than cached, so it always
  /// reflects the most enriched version of the accident - including the
  /// post-impact speed that arrives a few seconds later.
  DetectedImpact? get pendingImpact {
    final DetectedImpact? latest = detection.latestImpact;

    if (latest == null || identical(latest, _acknowledged)) {
      return null;
    }

    return latest;
  }

  /// Whether there is an impact that has not been acknowledged.
  bool get hasPendingAccident => pendingImpact != null;

  /// Whether [pendingImpact] can actually be reported.
  ///
  /// False when there is no pending impact, and false when the impact has no
  /// GPS fix, because the report endpoint requires coordinates. Kept separate
  /// from [hasPendingAccident] so the screen can tell "nothing has happened"
  /// apart from "something happened but cannot be sent", which are very
  /// different things to say to someone who may have just crashed.
  bool get canReportPendingAccident {
    final DetectedImpact? impact = pendingImpact;
    return impact != null && impact.hasLocation;
  }

  /// Why a pending impact cannot be reported, or null when it can.
  ///
  /// The wording names the position as the cause, because that is the only
  /// thing that can be missing: the detection layer never produces an impact
  /// without the sensor readings the report also needs.
  String? get blockingReason {
    final DetectedImpact? impact = pendingImpact;

    if (impact == null) {
      return null;
    }

    if (!impact.hasLocation) {
      return 'The impact has no GPS position, and the server needs one to '
          'report an accident. Take a fix on the Location screen, then report '
          'it.';
    }

    return null;
  }

  /// Marks the pending impact as handled, so it stops being offered.
  ///
  /// Called after a report attempt - successful or not - and when the driver
  /// clears the record. Clearing after any attempt is deliberate: a report that
  /// came back with an unknown outcome must not keep offering itself, because
  /// offering it again is exactly the automatic retry that is forbidden.
  void acknowledgePendingImpact() {
    final DetectedImpact? impact = detection.latestImpact;

    if (impact == _acknowledged) {
      return;
    }

    _acknowledged = impact;
    _notify();
  }

  /// Forgets the acknowledgement, for a fresh session.
  ///
  /// Does not by itself make an impact pending again unless the detector is
  /// holding one; it only clears the "already seen" mark.
  void reset() {
    if (_acknowledged == null) {
      return;
    }

    _acknowledged = null;
    _notify();
  }

  void _onDetectionChanged() => _notify();

  /// Notifies unless disposed.
  ///
  /// Guarded because the detection service can publish after this object has
  /// gone - a post-impact speed arrives seconds later - and notifying a disposed
  /// notifier throws.
  void _notify() {
    if (_isDisposed) {
      return;
    }

    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    detection.removeListener(_onDetectionChanged);
    super.dispose();
  }
}
