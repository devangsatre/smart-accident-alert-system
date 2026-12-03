import 'package:flutter/foundation.dart';

import '../models/api_exception.dart';
import '../models/driver_profile.dart';
import '../models/driver_profile_update.dart';
import '../services/driver_profile_service.dart';

/// Loads and holds the signed-in driver's own profile.
///
/// The states the screen must distinguish, and why each is separate:
///
/// * **Not loaded yet.** [hasLoaded] is false until a read has completed, so
///   the screen shows a spinner rather than an empty card it has not earned.
/// * **Loaded.** [profile] carries the record the backend returned.
/// * **Failed.** [error] carries the `ApiException` so the screen can show the
///   backend's own wording and offer a retry.
/// * **Saving.** [isSaving] is separate from [isLoading]: a save is a write,
///   and the form disables its button while one runs so it cannot be sent
///   twice.
///
/// A successful save replaces [profile] with what the server stored, so the
/// view screen never shows the values the app hoped it had sent. A *failed*
/// save leaves [profile] exactly as it was - those are still the values the
/// server holds, because the save did not happen.
///
/// Holds no `BuildContext` and touches no widgets, so it is testable without a
/// widget tree.
class DriverProfileController extends ChangeNotifier {
  DriverProfileController({required this.service});

  /// The read and write side of the profile.
  final DriverProfileService service;

  bool _isLoading = false;
  bool _hasLoaded = false;
  bool _isSaving = false;
  bool _isDisposed = false;
  DriverProfile? _profile;
  ApiException? _error;

  /// Whether a read is in flight.
  bool get isLoading => _isLoading;

  /// Whether a read has ever completed, successfully or not.
  bool get hasLoaded => _hasLoaded;

  /// Whether a save is in flight.
  bool get isSaving => _isSaving;

  /// The profile from the last successful read or save, or null when none has
  /// succeeded yet.
  DriverProfile? get profile => _profile;

  /// Whether there is a profile to show.
  bool get hasProfile => _profile != null;

  /// Why the last read or save failed, or null when it did not.
  ApiException? get error => _error;

  /// Whether the last operation failed.
  bool get hasError => _error != null;

  /// Whether the stored session is no longer usable.
  ///
  /// The screen uses this to tell the driver to sign in again instead of
  /// offering a retry that cannot succeed - a 401/403 is not a network blip.
  bool get requiresSignIn => _error?.requiresSignIn ?? false;

  /// Whether a retry could reasonably succeed.
  bool get isRetryable => _error?.isRetryable ?? true;

  /// Reads the profile. Never throws.
  ///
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
      _profile = await service.load();
      _error = null;
    } on ApiException catch (error) {
      // A failed refresh keeps the last good profile on screen. See the class
      // comment: a network blip must not blank the driver's own details.
      _error = error;
    } finally {
      _isLoading = false;
      _hasLoaded = true;
      _notify();
    }
  }

  /// Saves [update] and folds the stored result into [profile].
  ///
  /// Returns true when the backend accepted the change, false when it did not -
  /// the reason is on [error] either way. The edit form reads it from here
  /// rather than from a thrown exception, so a rejected save is an ordinary
  /// screen state and not a crash: typing an invalid phone number is the
  /// expected outcome of that box, not an exceptional one.
  Future<bool> save(DriverProfileUpdate update) async {
    if (_isSaving) {
      return false;
    }

    _isSaving = true;
    _error = null;
    _notify();

    try {
      _profile = await service.save(update);
      _error = null;
      _hasLoaded = true;
      return true;
    } on ApiException catch (error) {
      // The previous profile is left in place: it is still what the server
      // holds, because the save did not happen.
      _error = error;
      return false;
    } finally {
      _isSaving = false;
      _notify();
    }
  }

  /// Clears [error] without touching [profile].
  ///
  /// The edit form calls this on open, so a rejection from a previous attempt
  /// is not shown against fields the driver has not re-submitted yet.
  void clearError() {
    if (_error == null) {
      return;
    }

    _error = null;
    _notify();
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
