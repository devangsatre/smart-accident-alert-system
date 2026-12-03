import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/models/api_exception.dart';
import 'package:accident_alert_app/models/driver_profile.dart';
import 'package:accident_alert_app/models/driver_profile_update.dart';
import 'package:accident_alert_app/services/api_client.dart';
import 'package:accident_alert_app/services/api_endpoints.dart';
import 'package:accident_alert_app/services/driver_profile_service.dart';
import 'package:accident_alert_app/storage/session_store.dart';

import '../helpers/auth_test_data.dart';
import '../helpers/profile_test_data.dart';

/// The service under test, plus everything it was wired to.
class Harness {
  Harness({
    required this.service,
    required this.requests,
    required this.sessionStore,
  });

  final DriverProfileService service;
  final List<http.Request> requests;
  final SessionStore sessionStore;
}

/// Builds a service backed by a fake HTTP layer, already signed in.
///
/// `/api/driver/me` requires a token, and [ApiClient] refuses to send an
/// authenticated request without a session - so a harness that skipped the
/// sign-in would never reach the fake backend at all.
Future<Harness> buildHarness(
  Future<http.Response> Function(http.Request request) respond,
) async {
  final SessionStore sessionStore = SessionStore();
  await sessionStore.save(sampleSession());

  final List<http.Request> requests = <http.Request>[];

  final DriverProfileService service = DriverProfileService(
    apiClient: ApiClient(
      sessionStore: sessionStore,
      baseUrl: 'http://10.0.2.2:8081',
      httpClient: MockClient((http.Request request) {
        requests.add(request);
        return respond(request);
      }),
    ),
  );

  return Harness(
    service: service,
    requests: requests,
    sessionStore: sessionStore,
  );
}

/// The update most of these tests send.
DriverProfileUpdate update({
  String name = 'Rahul S Sharma',
  String phone = '9876543210',
  String vehicleNumber = 'MH-12-AB-9999',
  String bloodGroup = 'O+',
}) {
  return DriverProfileUpdate(
    name: name,
    phone: phone,
    vehicleNumber: vehicleNumber,
    bloodGroup: bloodGroup,
  );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('load', () {
    test('reads /api/driver/me with the token and no driver id', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(driverProfileBody(), 200),
      );

      await harness.service.load();

      final http.Request request = harness.requests.single;
      expect(request.method, 'GET');
      expect(request.url.path, ApiEndpoints.driverProfile);
      expect(request.url.path, '/api/driver/me');
      expect(request.url.queryParameters, isEmpty);
      expect(request.headers['Authorization'], startsWith('Bearer '));
    });

    test('parses the profile the backend returned', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          driverProfileBody(
            profile: driverProfileJson(
              name: 'Rahul Sharma',
              vehicleNumber: 'MH-12-AB-1234',
              bloodGroup: 'B+',
            ),
          ),
          200,
        ),
      );

      final DriverProfile profile = await harness.service.load();

      expect(profile.id, testDriverId);
      expect(profile.email, testEmail);
      expect(profile.name, 'Rahul Sharma');
      expect(profile.phone, '9876543210');
      expect(profile.vehicleNumber, 'MH-12-AB-1234');
      expect(profile.bloodGroup, 'B+');
    });

    test('an unset optional field reads as null', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          driverProfileBody(
            profile: driverProfileJson(vehicleNumber: null, bloodGroup: null),
          ),
          200,
        ),
      );

      final DriverProfile profile = await harness.service.load();

      expect(profile.vehicleNumber, isNull);
      expect(profile.bloodGroup, isNull);
    });

    test('a 2xx with no profile object is an unreadable response', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          jsonEncode(<String, dynamic>{
            'success': true,
            'message': 'Profile found',
            'data': null,
          }),
          200,
        ),
      );

      await expectLater(
        harness.service.load(),
        throwsA(
          isA<ApiException>().having(
            (ApiException error) => error.kind,
            'kind',
            ApiFailureKind.server,
          ),
        ),
      );
    });

    test('a 2xx whose data is not a usable profile is rejected', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          jsonEncode(<String, dynamic>{
            'success': true,
            'message': 'Profile found',
            // No id or email - nothing the app can identify.
            'data': <String, dynamic>{'name': 'Rahul Sharma'},
          }),
          200,
        ),
      );

      await expectLater(harness.service.load(), throwsA(isA<ApiException>()));
    });

    test('a rejected token surfaces as unauthorized', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(errorBody('Unauthorized'), 401),
      );

      await expectLater(
        harness.service.load(),
        throwsA(
          isA<ApiException>()
              .having(
                (ApiException error) => error.kind,
                'kind',
                ApiFailureKind.unauthorized,
              )
              .having(
                (ApiException error) => error.requiresSignIn,
                'requiresSignIn',
                isTrue,
              ),
        ),
      );
    });

    test('a missing driver behind a valid token is notFound', () async {
      final Harness harness = await buildHarness(
        (_) async =>
            http.Response(errorBody('Driver not found with id: 7'), 404),
      );

      await expectLater(
        harness.service.load(),
        throwsA(
          isA<ApiException>().having(
            (ApiException error) => error.kind,
            'kind',
            ApiFailureKind.notFound,
          ),
        ),
      );
    });

    test('an unreachable backend is reported as a network failure', () async {
      final Harness harness = await buildHarness(
        (_) async => throw http.ClientException('connection refused'),
      );

      await expectLater(
        harness.service.load(),
        throwsA(
          isA<ApiException>().having(
            (ApiException error) => error.kind,
            'kind',
            ApiFailureKind.network,
          ),
        ),
      );
    });
  });

  group('save', () {
    test('PUTs the four editable fields to /api/driver/me', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          driverProfileBody(message: 'Profile updated successfully'),
          200,
        ),
      );

      await harness.service.save(update());

      final http.Request request = harness.requests.single;
      expect(request.method, 'PUT');
      expect(request.url.path, ApiEndpoints.driverProfile);
      expect(request.headers['Authorization'], startsWith('Bearer '));

      final Map<String, dynamic> body =
          jsonDecode(request.body) as Map<String, dynamic>;

      // Exactly DriverProfileUpdateRequest's four fields. A body carrying
      // email, password, deviceId or isActive would be asking the backend to
      // change something it deliberately cannot.
      expect(body, <String, dynamic>{
        'name': 'Rahul S Sharma',
        'phone': '9876543210',
        'vehicleNumber': 'MH-12-AB-9999',
        'bloodGroup': 'O+',
      });
    });

    test('returns the profile as stored, not what was sent', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          driverProfileBody(
            // The server stored the trimmed name; the app must show its answer.
            profile: driverProfileJson(name: 'Rahul S Sharma'),
            message: 'Profile updated successfully',
          ),
          200,
        ),
      );

      final DriverProfile stored = await harness.service.save(
        update(name: '  Rahul S Sharma  '),
      );

      expect(stored.name, 'Rahul S Sharma');
    });

    test('clearing an optional field sends an empty string', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(driverProfileBody(), 200),
      );

      await harness.service.save(update(vehicleNumber: '', bloodGroup: ''));

      final Map<String, dynamic> body =
          jsonDecode(harness.requests.single.body) as Map<String, dynamic>;

      expect(body['vehicleNumber'], '');
      expect(body['bloodGroup'], '');
    });

    test('a 400 carries the backend wording to the screen', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          errorBody('Validation failed: Phone must be exactly 10 digits'),
          400,
        ),
      );

      await expectLater(
        harness.service.save(update(phone: '123')),
        throwsA(
          isA<ApiException>()
              .having(
                (ApiException error) => error.kind,
                'kind',
                ApiFailureKind.validation,
              )
              .having(
                (ApiException error) => error.message,
                'message',
                'Phone must be exactly 10 digits',
              ),
        ),
      );
    });

    test(
      'a 409 for a taken phone number is a duplicate, not a crash',
      () async {
        final Harness harness = await buildHarness(
          (_) async => http.Response(
            errorBody('Phone already registered: 9123456789'),
            409,
          ),
        );

        await expectLater(
          harness.service.save(update(phone: '9123456789')),
          throwsA(
            isA<ApiException>()
                .having(
                  (ApiException error) => error.kind,
                  'kind',
                  ApiFailureKind.duplicate,
                )
                .having(
                  (ApiException error) => error.message,
                  'message',
                  'Phone already registered: 9123456789',
                ),
          ),
        );
      },
    );

    test('a 401 while saving requires signing in again', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(errorBody('Unauthorized'), 401),
      );

      await expectLater(
        harness.service.save(update()),
        throwsA(
          isA<ApiException>().having(
            (ApiException error) => error.requiresSignIn,
            'requiresSignIn',
            isTrue,
          ),
        ),
      );
    });

    test('a 200 without the stored profile is rejected', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          jsonEncode(<String, dynamic>{
            'success': true,
            'message': 'Profile updated successfully',
            'data': null,
          }),
          200,
        ),
      );

      await expectLater(
        harness.service.save(update()),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('authentication', () {
    test('refuses to send without a session', () async {
      final List<http.Request> requests = <http.Request>[];

      final DriverProfileService service = DriverProfileService(
        apiClient: ApiClient(
          sessionStore: SessionStore(),
          baseUrl: 'http://10.0.2.2:8081',
          httpClient: MockClient((http.Request request) {
            requests.add(request);
            return Future<http.Response>.value(
              http.Response(driverProfileBody(), 200),
            );
          }),
        ),
      );

      await expectLater(
        service.load(),
        throwsA(
          isA<ApiException>().having(
            (ApiException error) => error.kind,
            'kind',
            ApiFailureKind.unauthorized,
          ),
        ),
      );

      expect(
        requests,
        isEmpty,
        reason: 'a request the backend is certain to reject is not sent',
      );
    });
  });
}
