import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/location_sample.dart';

import '../helpers/fake_location_source.dart';

void main() {
  group('formattedCoordinates', () {
    test('renders both axes with six decimal places', () {
      final LocationSample fix = sampleLocationSample(
        latitude: 19.8762,
        longitude: 75.3433,
      );

      expect(fix.formattedCoordinates, '19.876200, 75.343300');
    });

    test('keeps the sign on a southern/western fix', () {
      final LocationSample fix = sampleLocationSample(
        latitude: -33.8688,
        longitude: -70.6693,
      );

      expect(fix.formattedCoordinates, '-33.868800, -70.669300');
    });
  });

  group('mapsUrl', () {
    test('drops the raw coordinates into a Google Maps query', () {
      final LocationSample fix = sampleLocationSample(
        latitude: 19.8762,
        longitude: 75.3433,
      );

      expect(fix.mapsUrl, 'https://maps.google.com/?q=19.8762,75.3433');
    });
  });

  group('isLowAccuracy', () {
    test('is false when the device reported no accuracy at all', () {
      final LocationSample fix = sampleLocationSample(accuracyMeters: null);

      expect(fix.isLowAccuracy, isFalse);
    });

    test('is false for an accuracy inside the threshold', () {
      final LocationSample fix = sampleLocationSample(accuracyMeters: 5);

      expect(fix.isLowAccuracy, isFalse);
    });

    test('is false exactly at the threshold, true just past it', () {
      expect(
        sampleLocationSample(
          accuracyMeters: LocationSample.lowAccuracyThresholdMeters,
        ).isLowAccuracy,
        isFalse,
      );
      expect(
        sampleLocationSample(
          accuracyMeters: LocationSample.lowAccuracyThresholdMeters + 0.1,
        ).isLowAccuracy,
        isTrue,
      );
    });
  });

  group('unknown versus zero', () {
    test('a missing speed stays null rather than becoming stationary', () {
      final LocationSample fix = sampleLocationSample(speedKmh: null);

      expect(fix.speedKmh, isNull);
    });

    test('a reported zero speed is kept as zero', () {
      final LocationSample fix = sampleLocationSample(speedKmh: 0);

      expect(fix.speedKmh, 0);
    });
  });
}
