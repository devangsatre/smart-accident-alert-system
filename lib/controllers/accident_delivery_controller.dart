import 'package:flutter/foundation.dart';

import '../models/accident_delivery_status.dart';
import '../models/api_exception.dart';
import '../services/accident_delivery_service.dart';

/// Loads and holds the delivery status for one accident.
///
/// Kept separate from `AccidentAlertController` on purpose. That controller
/// guards a one-shot, irreversible send; this one performs a repeatable read.
/// Mixing them would put "you may ask this again" and "you may never send this
/// again" behind a single object, and one of those rules would be applied to the
/// wrong action.
///
/// The rules it does enforce:
///
/// * **Never guesses.** Until a status has been read, [status] is null and the
///   panel says so. It never synthesises an empty status, because "nothing has
///   been attempted" and "we have not asked yet" are different claims about an
///   emergency.
/// * **Refreshing is safe and repeatable.** A read changes nothing, so
///   [refresh] may be called as often as the driver likes.
/// * **A failed read keeps the last good one.** A network blip should not blank
///   the screen that is telling a driver who has been told about their crash.
class AccidentDeliveryController extends ChangeNotifier {
  AccidentDeliveryController({required this.service});

  /// The only object this controller talks to.
  final AccidentDeliveryService service;

  bool _isLoading = false;
  bool _isDisposed = false;
  int? _accidentId;
  AccidentDeliveryStatus? _status;
  ApiException? _error;

  /// Whether a read is in flight.
  bool get isLoading => _isLoading;

  /// The accident being described, once one has been set.
  int? get accidentId => _accidentId;

  /// The most recent status read for [accidentId], or null when none has
  /// succeeded yet.
  ///
  /// Survives a failed refresh: the last known-good reading is more useful to a
  /// driver than a blank panel, as long as [error] is shown alongside it.
  AccidentDeliveryStatus? get status => _status;

  /// Why the last read failed, or null when it did not.
  ApiException? get error => _error;

  /// Whether there is a status to show.
  bool get hasStatus => _status != null;

  /// Whether the last read failed.
  bool get hasError => _error != null;

  /// Points the controller at [accidentId] and clears anything read for a
  /// different accident.
  ///
  /// Clearing on change is deliberate: showing the previous crash's delivery
  /// lines against a new accident id would claim that contacts had been told
  /// about a crash they were never told about.
  void setAccident(int? accidentId) {
    if (_accidentId == accidentId) {
      return;
    }

    _accidentId = accidentId;
    _status = null;
    _error = null;
    _notify();
  }

  /// Reads the delivery status for the accident this controller is pointed at.
  ///
  /// Does nothing when no accident has been set. Never throws: a failure is
  /// recorded on [error] so the panel can show it, and the call remains
  /// repeatable.
  Future<void> refresh() async {
    final int? accidentId = _accidentId;

    if (accidentId == null || _isLoading) {
      return;
    }

    _isLoading = true;
    _error = null;
    _notify();

    try {
      final AccidentDeliveryStatus status = await service.statusFor(accidentId);

      // A response that arrived after the controller was pointed at a
      // different accident describes the wrong crash and is discarded.
      if (_accidentId != accidentId) {
        return;
      }

      _status = status;
      _error = null;
    } on ApiException catch (error) {
      if (_accidentId != accidentId) {
        return;
      }

      _error = error;
    } finally {
      _isLoading = false;
      _notify();
    }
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
    super.dispose();
  }
}
