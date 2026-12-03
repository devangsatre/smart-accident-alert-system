import 'package:flutter/foundation.dart';

import '../models/accident_history_entry.dart';
import '../models/api_exception.dart';
import '../services/accident_history_service.dart';

/// Loads and holds the signed-in driver's accident history.
///
/// The four states the screen must be able to show, and the rules behind them:
///
/// * **First load.** [hasLoaded] is false until a read has completed, so the
///   screen shows a spinner rather than an empty state it has not earned.
/// * **Empty.** A successful read that returned no rows is [isEmpty] - distinct
///   from "nothing read yet". "You have no accidents on record" and "we have not
///   asked" are different claims, and only the first is true here.
/// * **Failure.** [error] carries the `ApiException` so the screen can render
///   the backend's own message and offer a retry.
/// * **Refresh.** [entries] is replaced only by a *successful* read. A failed
///   pull-to-refresh after a good load keeps the rows on screen with the error
///   alongside them, because blanking a crash log on a network blip is worse
///   than showing rows that are a minute stale.
///
/// Holds no `BuildContext` and touches no widgets, so it is testable without a
/// widget tree.
class AccidentHistoryController extends ChangeNotifier {
  AccidentHistoryController({required this.service, required this.driverId});

  /// The read side of the history.
  final AccidentHistoryService service;

  /// The signed-in driver, taken from the session - never typed by the user.
  ///
  /// The backend scopes the response to the caller's token and 403s a request
  /// naming anybody else, so this is a cross-check rather than the security
  /// boundary. It is still never taken from user input.
  final int driverId;

  bool _isLoading = false;
  bool _hasLoaded = false;
  bool _isDisposed = false;
  List<AccidentHistoryEntry> _entries = const <AccidentHistoryEntry>[];
  ApiException? _error;

  /// Whether a read is in flight.
  bool get isLoading => _isLoading;

  /// Whether a read has ever completed, successfully or not.
  ///
  /// Distinguishes "still looking" from "looked, found nothing".
  bool get hasLoaded => _hasLoaded;

  /// The rows from the last successful read, newest first.
  List<AccidentHistoryEntry> get entries => _entries;

  /// Why the last read failed, or null when it did not.
  ApiException? get error => _error;

  /// Whether the last read failed.
  bool get hasError => _error != null;

  /// Whether a successful read returned no rows.
  bool get isEmpty => _hasLoaded && _entries.isEmpty && _error == null;

  /// Whether the stored session is no longer usable.
  ///
  /// The screen uses this to tell the driver to sign in again instead of
  /// offering a retry that cannot succeed - a 401/403 is not a network blip.
  bool get requiresSignIn => _error?.requiresSignIn ?? false;

  /// Whether a retry could reasonably succeed.
  bool get isRetryable => _error?.isRetryable ?? true;

  /// Reads the history, replacing [entries] only on success.
  ///
  /// Never throws: a failure is recorded on [error] for the screen to show.
  /// Concurrent calls are ignored while one is in flight, so a pull-to-refresh
  /// on top of the initial load does not fire two identical requests.
  Future<void> load() async {
    if (_isLoading) {
      return;
    }

    _isLoading = true;
    _error = null;
    _notify();

    try {
      final List<AccidentHistoryEntry> entries = await service.historyFor(
        driverId,
      );

      _entries = entries;
      _error = null;
    } on ApiException catch (error) {
      // The previous entries are deliberately left in place. See the class
      // comment: a failed refresh must not erase a list that was read
      // successfully a moment ago.
      _error = error;
    } finally {
      _isLoading = false;
      _hasLoaded = true;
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
