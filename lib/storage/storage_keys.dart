/// Keys used with `flutter_secure_storage`.
///
/// Collecting them in one place avoids typos from repeating string literals
/// across files, and makes it obvious which values the app persists.
class StorageKeys {
  // Prevents this class from being instantiated - it only holds constants.
  StorageKeys._();

  /// Stable per-installation device identifier. Required by the backend's
  /// driver registration (`deviceId`).
  static const String deviceId = 'device_id';

  /// The signed-in driver's session (JWT plus identity), stored as a single
  /// JSON object.
  ///
  /// One key rather than one per field, so a session can never be observed in
  /// a half-written state: either the whole record is there or it is not.
  /// The JWT lives here and only here - the signing secret never leaves the
  /// backend.
  static const String authSession = 'auth_session';
}
