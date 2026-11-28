import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/storage/device_id_provider.dart';
import 'package:accident_alert_app/storage/storage_keys.dart';

/// Matches a canonical UUID, e.g. `11111111-2222-4333-8444-555555555555`.
final RegExp _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

void main() {
  // `setMockInitialValues` swaps secure storage for an in-memory map, so these
  // tests run on the host machine with no device and no plugins.
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  test('first launch creates a UUID and stores it', () async {
    final String deviceId = await DeviceIdProvider().getOrCreate();

    expect(
      deviceId,
      matches(_uuidPattern),
      reason: 'the device id must be a UUID the backend can store',
    );

    final Map<String, String> stored = await const FlutterSecureStorage()
        .readAll();
    expect(stored[StorageKeys.deviceId], deviceId);
  });

  test('later launches reuse the stored id instead of creating a new one', () async {
    final String firstLaunch = await DeviceIdProvider().getOrCreate();

    // A brand new provider stands in for the next app launch.
    final String secondLaunch = await DeviceIdProvider().getOrCreate();

    expect(secondLaunch, firstLaunch);
  });

  test('an id saved by an earlier version of the app is reused as-is', () async {
    const String existingId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      StorageKeys.deviceId: existingId,
    });

    expect(await DeviceIdProvider().getOrCreate(), existingId);
  });

  test('a blank stored value is replaced by a real id', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      StorageKeys.deviceId: '   ',
    });

    final String deviceId = await DeviceIdProvider().getOrCreate();

    expect(deviceId.trim(), isNotEmpty);
    expect(deviceId, matches(_uuidPattern));
  });

  test('clear() forces a new id on the next call', () async {
    final DeviceIdProvider provider = DeviceIdProvider();
    final String before = await provider.getOrCreate();

    await provider.clear();
    final String after = await provider.getOrCreate();

    expect(after, isNot(before));
    expect(after, matches(_uuidPattern));
  });
}
