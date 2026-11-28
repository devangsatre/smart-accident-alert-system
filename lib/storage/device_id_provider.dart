import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import 'storage_keys.dart';

/// Supplies the stable device identifier that the backend expects.
///
/// Driver registration on the backend requires a `deviceId`, stored in a
/// UNIQUE column, so the value must stay the same for this installation. It is
/// generated once as a random UUID (version 4) and then read back on every
/// later launch.
///
/// Why secure storage rather than SharedPreferences: the project rule is that
/// nothing sensitive is written to plain SharedPreferences. The device id is
/// not a secret by itself, but the JWT will be kept here too, and using one
/// storage mechanism for everything is easier to reason about than mixing two.
class DeviceIdProvider {
  /// [storage] can be supplied by tests; production code uses the default.
  DeviceIdProvider({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  /// Returns the stored device id, creating and persisting one on first run.
  ///
  /// Throws if secure storage is unavailable; callers should handle that
  /// rather than let the app hang on the splash screen.
  Future<String> getOrCreate() async {
    final String? existing = await _storage.read(key: StorageKeys.deviceId);

    if (existing != null && existing.trim().isNotEmpty) {
      return existing;
    }

    final String created = const Uuid().v4();
    await _storage.write(key: StorageKeys.deviceId, value: created);
    return created;
  }

  /// Deletes the stored device id.
  ///
  /// Intended for development/testing only. The next [getOrCreate] call will
  /// produce a *different* id, which registers as a new device on the backend
  /// - useful when you need to get past the UNIQUE `deviceId` constraint.
  Future<void> clear() => _storage.delete(key: StorageKeys.deviceId);
}
