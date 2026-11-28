import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/auth_session.dart';
import 'storage_keys.dart';

/// Keeps the signed-in driver's session in secure storage.
///
/// Responsibilities are deliberately narrow: read it, write it, delete it.
/// Deciding *when* to sign out, and what to do about an expired token, belongs
/// to `AuthService`.
///
/// The session is also cached in memory ([current]) because the API client
/// needs the token synchronously while building request headers, and secure
/// storage is asynchronous. [restore] is what fills that cache at startup.
class SessionStore {
  /// [storage] can be supplied by tests; production code uses the default.
  SessionStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  AuthSession? _cached;

  /// The session currently held in memory, or null when signed out.
  ///
  /// Null until [restore] or [save] has run at least once.
  AuthSession? get current => _cached;

  /// Loads the stored session into memory.
  ///
  /// Returns null - and erases the stored record - when nothing is stored,
  /// when the record is unreadable, or when the token has already expired.
  /// Erasing an expired token here means the rest of the app never has to
  /// decide what to do with one.
  ///
  /// Throws only if secure storage itself is unavailable; the caller (the
  /// splash screen) already handles that the same way it handles a device id
  /// failure.
  Future<AuthSession?> restore() async {
    final String? raw = await _storage.read(key: StorageKeys.authSession);

    if (raw == null || raw.isEmpty) {
      _cached = null;
      return null;
    }

    final AuthSession? session = _decode(raw);

    if (session == null) {
      await clear();
      return null;
    }

    if (session.isExpired) {
      await clear();
      return null;
    }

    _cached = session;
    return session;
  }

  /// Writes [session] to secure storage and to the in-memory cache.
  Future<void> save(AuthSession session) async {
    await _storage.write(
      key: StorageKeys.authSession,
      value: jsonEncode(session.toJson()),
    );
    _cached = session;
  }

  /// Forgets the session, in storage and in memory.
  ///
  /// Safe to call when nothing is stored.
  Future<void> clear() async {
    _cached = null;
    await _storage.delete(key: StorageKeys.authSession);
  }

  /// Parses a stored record, returning null for anything unusable.
  ///
  /// A record that cannot be parsed is a dead session, not an error worth
  /// interrupting startup for.
  AuthSession? _decode(String raw) {
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      return AuthSession.fromJson(decoded);
    } on FormatException {
      return null;
    }
  }
}
