import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/auth_session.dart';
import 'package:accident_alert_app/storage/session_store.dart';
import 'package:accident_alert_app/storage/storage_keys.dart';

import '../helpers/auth_test_data.dart';

/// Reads the raw record so tests can prove the store really writes and erases,
/// rather than only moving an in-memory field around.
Future<String?> _rawStoredValue() {
  return const FlutterSecureStorage().read(key: StorageKeys.authSession);
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  test('restore returns null when nothing has been stored', () async {
    expect(await SessionStore().restore(), isNull);
  });

  test('a saved session is written to secure storage and read back', () async {
    final SessionStore store = SessionStore();
    final AuthSession session = sampleSession(name: 'Rahul Sharma');

    await store.save(session);

    expect(await _rawStoredValue(), isNotNull);
    expect(store.current?.token, session.token);

    // A brand new store stands in for the next app launch.
    final AuthSession? restored = await SessionStore().restore();

    expect(restored, isNotNull);
    expect(restored!.token, session.token);
    expect(restored.driverId, session.driverId);
    expect(restored.name, 'Rahul Sharma');
    expect(restored.email, testEmail);
    expect(restored.tokenType, 'Bearer');
  });

  test('the token travels with its expiry', () async {
    await SessionStore().save(sampleSession());

    final AuthSession? restored = await SessionStore().restore();

    expect(restored?.expiresAt, isNotNull);
  });

  test('restore erases a session whose token has expired', () async {
    final SessionStore store = SessionStore();
    await store.save(sampleSession(expiresIn: const Duration(minutes: -1)));

    final SessionStore nextLaunch = SessionStore();

    expect(await nextLaunch.restore(), isNull);
    expect(await _rawStoredValue(), isNull, reason: 'the dead token is gone');
  });

  test('a session with no expiry claim is kept', () async {
    // The app cannot prove such a token is dead, and the backend still
    // rejects it on use if it is. Treating "unknown" as "expired" would sign
    // out people whose backend stopped sending exp.
    const String tokenWithoutExp = 'aGVhZGVy.eyJzdWIiOiJhQGIuY29tIn0.c2ln';
    await SessionStore().save(
      AuthSession(
        token: tokenWithoutExp,
        tokenType: 'Bearer',
        driverId: testDriverId,
        name: 'No Expiry',
        email: testEmail,
      ),
    );

    final AuthSession? restored = await SessionStore().restore();

    expect(restored, isNotNull);
    expect(restored!.expiresAt, isNull);
  });

  test('restore erases a record it cannot parse', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      StorageKeys.authSession: 'not json at all',
    });

    expect(await SessionStore().restore(), isNull);
    expect(await _rawStoredValue(), isNull);
  });

  test('restore erases a record that is complete JSON but not a session',
      () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      StorageKeys.authSession: jsonEncode(<String, dynamic>{
        'token': '',
        'driverId': 'seven',
      }),
    });

    expect(await SessionStore().restore(), isNull);
    expect(await _rawStoredValue(), isNull);
  });

  test('clear removes both the stored record and the cached session', () async {
    final SessionStore store = SessionStore();
    await store.save(sampleSession());
    expect(store.current, isNotNull);

    await store.clear();

    expect(store.current, isNull);
    expect(await _rawStoredValue(), isNull);
    expect(await store.restore(), isNull);
  });

  test('clear is safe when nothing was ever stored', () async {
    await expectLater(SessionStore().clear(), completes);
  });
}
