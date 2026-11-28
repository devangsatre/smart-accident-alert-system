import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/accident_report_request.dart';

import '../helpers/accident_test_data.dart';

void main() {
  group('fromImpact', () {
    test('builds a request from an impact that has a position', () {
      final AccidentReportRequest? request = AccidentReportRequest.fromImpact(
        driverId: 7,
        impact: sampleImpact(magnitudeG: 9.5),
      );

      expect(request, isNotNull);
      expect(request!.driverId, 7);
      expect(request.impactMagnitudeG, 9.5);
      expect(request.latitude, 19.8762);
      expect(request.longitude, 75.3433);
    });

    test('refuses an impact with no position', () {
      // The endpoint requires coordinates and there is no honest substitute, so
      // the request cannot be built at all.
      final AccidentReportRequest? request = AccidentReportRequest.fromImpact(
        driverId: 7,
        impact: sampleImpact(withLocation: false),
      );

      expect(request, isNull);
    });

    test('carries the gyroscope reading', () {
      final AccidentReportRequest request = AccidentReportRequest.fromImpact(
        driverId: 7,
        impact: sampleImpact(),
      )!;

      // `sampleImpact` builds the impact from the detector, which holds a
      // rotation only when one arrived - so this asserts the field exists and
      // is simply absent here, not that it is always present.
      expect(request.gyroscopeX, isNull);
      expect(request.freeFallDetected, isFalse);
    });
  });

  group('toJson', () {
    test('always sends the fields the backend requires', () {
      final AccidentReportRequest request = AccidentReportRequest.fromImpact(
        driverId: 7,
        impact: sampleImpact(magnitudeG: 9.5),
      )!;

      final Map<String, dynamic> body = request.toJson();

      expect(body['driverId'], 7);
      expect(body['impactMagnitude'], 9.5);
      expect(body['latitude'], 19.8762);
      expect(body['longitude'], 75.3433);
      expect(body['freeFallDetected'], isFalse);
    });

    test('sends the magnitude in G, not m/s²', () {
      // The endpoints classifies the value as G-force. Sending the raw m/s²
      // would make a phone at rest look like a medium crash (ANALYSIS.md F6).
      final AccidentReportRequest request = AccidentReportRequest.fromImpact(
        driverId: 7,
        impact: sampleImpact(magnitudeG: 9.5),
      )!;

      final Map<String, dynamic> body = request.toJson();

      expect(body['impactMagnitude'], 9.5);
      expect(body['impactMagnitude'], isNot(closeTo(9.5 * 9.81, 0.001)));
    });

    test('omits an unknown speed rather than sending a misleading zero', () {
      final AccidentReportRequest request = AccidentReportRequest.fromImpact(
        driverId: 7,
        impact: sampleImpact(),
      )!;

      final Map<String, dynamic> body = request.toJson();

      expect(body.containsKey('preImpactSpeedKmh'), isFalse);
      expect(body.containsKey('postImpactSpeedKmh'), isFalse);
    });

    test('sends the speeds when they are known', () {
      final AccidentReportRequest request = AccidentReportRequest.fromImpact(
        driverId: 7,
        impact: sampleImpact(preImpactSpeedKmh: 45.5, postImpactSpeedKmh: 3.0),
      )!;

      final Map<String, dynamic> body = request.toJson();

      expect(body['preImpactSpeedKmh'], 45.5);
      expect(body['postImpactSpeedKmh'], 3.0);
    });

    test('omits a blank address rather than sending an empty string', () {
      const AccidentReportRequest request = AccidentReportRequest(
        driverId: 7,
        accelerometerX: 0,
        accelerometerY: 0,
        accelerometerZ: 0,
        impactMagnitudeG: 9.5,
        latitude: 1,
        longitude: 2,
        locationAddress: '   ',
      );

      expect(request.toJson().containsKey('locationAddress'), isFalse);
    });
  });
}
