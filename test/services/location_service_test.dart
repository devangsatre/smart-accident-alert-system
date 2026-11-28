import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/location_sample.dart';
import 'package:accident_alert_app/models/location_status.dart';
import 'package:accident_alert_app/sensors/location_source.dart';
import 'package:accident_alert_app/services/location_service.dart';

import '../helpers/fake_location_source.dart';

/// The service under test plus the fake it was wired to.
class Harness {
  Harness({required this.service, required this.source});

  final LocationService service;
  final FakeLocationSource source;
}

Harness buildHarness() {
  final FakeLocationSource source = FakeLocationSource();
  return Harness(
    service: LocationService(source: source),
    source: source,
  );
}

void main() {
  group('checkStatus', () {
    test('passes the source\'s answer straight through', () async {
      final Harness harness = buildHarness();
      harness.source.status = LocationStatus.serviceDisabled;

      expect(
        await harness.service.checkStatus(),
        LocationStatus.serviceDisabled,
      );
      expect(harness.source.checkStatusCalls, 1);
    });

    test('does not take a fix', () async {
      final Harness harness = buildHarness();

      await harness.service.checkStatus();

      expect(harness.source.fixCalls, 0);
    });
  });

  group('requestPermission', () {
    test('delegates to the source and reports what it returned', () async {
      final Harness harness = buildHarness();
      harness.source.status = LocationStatus.deniedForever;

      expect(
        await harness.service.requestPermission(),
        LocationStatus.deniedForever,
      );
      expect(harness.source.requestPermissionCalls, 1);
    });
  });

  group('takeFix', () {
    test('returns the fix and caches it as latestFix', () async {
      final Harness harness = buildHarness();
      final LocationSample sample = sampleLocationSample(latitude: 19.8762);

      harness.source.fix = sample;

      expect(harness.service.hasFix, isFalse);
      expect(harness.service.latestFix, isNull);

      final LocationSample fix = await harness.service.takeFix();

      expect(fix.latitude, 19.8762);
      expect(harness.service.hasFix, isTrue);
      expect(harness.service.latestFix, same(sample));
    });

    test('keeps the previous fix when a later attempt fails', () async {
      final Harness harness = buildHarness();
      final LocationSample good = sampleLocationSample(latitude: 19.8762);
      harness.source.fix = good;

      await harness.service.takeFix();

      harness.source.fixError = const LocationUnavailableException(
        'No GPS fix arrived in time.',
      );

      await expectLater(
        harness.service.takeFix(),
        throwsA(isA<LocationUnavailableException>()),
      );

      // The failed attempt did not overwrite the good older fix.
      expect(harness.service.latestFix, same(good));
    });

    test('rethrows the typed failure so the screen can word it', () async {
      final Harness harness = buildHarness();
      harness.source.fixError = const LocationUnavailableException(
        'This device could not produce a location fix.',
      );

      await expectLater(
        harness.service.takeFix(),
        throwsA(
          isA<LocationUnavailableException>().having(
            (LocationUnavailableException error) => error.message,
            'message',
            'This device could not produce a location fix.',
          ),
        ),
      );

      expect(harness.service.hasFix, isFalse);
    });
  });

  group('openAppSettings', () {
    test('delegates to the source and reports its result', () async {
      final Harness harness = buildHarness();

      expect(await harness.service.openAppSettings(), isTrue);
      expect(harness.source.openAppSettingsCalls, 1);
    });
  });

  group('clear', () {
    test('forgets the cached fix', () async {
      final Harness harness = buildHarness();

      await harness.service.takeFix();
      expect(harness.service.hasFix, isTrue);

      harness.service.clear();

      expect(harness.service.hasFix, isFalse);
      expect(harness.service.latestFix, isNull);
    });

    test('is safe to call when nothing is cached', () {
      final Harness harness = buildHarness();

      expect(harness.service.clear, returnsNormally);
      expect(harness.service.hasFix, isFalse);
    });
  });
}
