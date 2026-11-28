import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/models/api_exception.dart';
import 'package:accident_alert_app/models/auth_session.dart';
import 'package:accident_alert_app/models/registration_details.dart';
import 'package:accident_alert_app/services/api_client.dart';
import 'package:accident_alert_app/services/api_endpoints.dart';
import 'package:accident_alert_app/services/auth_service.dart';
import 'package:accident_alert_app/storage/session_store.dart';

import '../helpers/auth_test_data.dart';

/// An [AuthService] backed by a fake HTTP layer, plus the requests it made.
class Harness {
  Harness({
    required this.service,
    required this.requests,
    required this.sessionStore,
  });

  final AuthService service;
  final List<http.Request> requests;
  final SessionStore sessionStore;
}

Harness buildHarness(
  Future<http.Response> Function(http.Request request) respond,
) {
  final SessionStore sessionStore = SessionStore();
  final List<http.Request> requests = <http.Request>[];

  final AuthService service = AuthService(
    apiClient: ApiClient(
      sessionStore: sessionStore,
      baseUrl: 'http://10.0.2.2:8081',
      httpClient: MockClient((http.Request request) {
        requests.add(request);
        return respond(request);
      }),
    ),
    sessionStore: sessionStore,
  );

  return Harness(
    service: service,
    requests: requests,
    sessionStore: sessionStore,
  );
}

/// The full register-then-login pair the backend requires.
Future<http.Response> registerThenLogin(http.Request request) async {
  if (request.url.path == ApiEndpoints.register) {
    return http.Response(registerSuccessBody(), 201);
  }
  return http.Response(loginSuccessBody(), 200);
}

RegistrationDetails details({String email = testEmail}) {
  return RegistrationDetails(
    name: 'Rahul Sharma',
    email: email,
    password: 'secret123',
    phone: '9876543210',
    deviceId: testDeviceId,
  );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('login', () {
    test('posts the credentials to the login endpoint', () async {
      final Harness harness = buildHarness(
        (_) async => http.Response(loginSuccessBody(), 200),
      );

      await harness.service.login(email: testEmail, password: 'secret123');

      final http.Request request = harness.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, ApiEndpoints.login);
      expect(jsonDecode(request.body), <String, dynamic>{
        'email': testEmail,
        'password': 'secret123',
      });
    });

    test('trims stray whitespace from the email', () async {
      // A trailing space from a phone keyboard is not a wrong password.
      final Harness harness = buildHarness(
        (_) async => http.Response(loginSuccessBody(), 200),
      );

      await harness.service.login(email: '  $testEmail  ', password: 'x');

      expect(
        (jsonDecode(harness.requests.single.body)
            as Map<String, dynamic>)['email'],
        testEmail,
      );
    });

    test('returns and stores the session', () async {
      final Harness harness = buildHarness(
        (_) async => http.Response(loginSuccessBody(), 200),
      );

      final AuthSession session = await harness.service.login(
        email: testEmail,
        password: 'secret123',
      );

      expect(session.driverId, testDriverId);
      expect(session.email, testEmail);
      expect(session.token, isNotEmpty);
      expect(session.authorizationHeader, startsWith('Bearer '));
      expect(harness.sessionStore.current?.token, session.token);
      expect(harness.service.currentSession?.driverId, testDriverId);
    });

    test(
      'a rejected password surfaces the backend message and stores nothing',
      () async {
        final Harness harness = buildHarness(
          (_) async =>
              http.Response(errorBody('Invalid email or password'), 401),
        );

        await expectLater(
          harness.service.login(email: testEmail, password: 'wrong'),
          throwsA(
            isA<ApiException>()
                .having(
                  (ApiException error) => error.kind,
                  'kind',
                  ApiFailureKind.unauthorized,
                )
                .having(
                  (ApiException error) => error.message,
                  'message',
                  'Invalid email or password',
                ),
          ),
        );

        expect(harness.sessionStore.current, isNull);
      },
    );

    test('a success body missing the token stores nothing', () async {
      final Harness harness = buildHarness(
        (_) async => http.Response(
          jsonEncode(<String, dynamic>{
            'success': true,
            'message': 'Login successful',
            'data': <String, dynamic>{'name': 'No Token'},
          }),
          200,
        ),
      );

      await expectLater(
        harness.service.login(email: testEmail, password: 'secret123'),
        throwsA(isA<ApiException>()),
      );

      expect(harness.sessionStore.current, isNull);
    });

    test('a success body with no data object stores nothing', () async {
      final Harness harness = buildHarness(
        (_) async => http.Response(
          jsonEncode(<String, dynamic>{
            'success': true,
            'message': 'Login successful',
            'data': null,
          }),
          200,
        ),
      );

      await expectLater(
        harness.service.login(email: testEmail, password: 'secret123'),
        throwsA(isA<ApiException>()),
      );

      expect(harness.sessionStore.current, isNull);
    });
  });

  group('register', () {
    test('creates the account and then signs in', () async {
      // The backend's register endpoint returns the driver record, not a
      // token, so an account is only usable after a login.
      final Harness harness = buildHarness(registerThenLogin);

      final AuthSession session = await harness.service.register(details());

      expect(harness.requests, hasLength(2));
      expect(harness.requests.first.url.path, ApiEndpoints.register);
      expect(harness.requests.last.url.path, ApiEndpoints.login);
      expect(session.driverId, testDriverId);
      expect(harness.sessionStore.current, isNotNull);
    });

    test('sends exactly the fields DriverRegisterRequest declares', () async {
      final Harness harness = buildHarness(registerThenLogin);

      await harness.service.register(details());

      final Map<String, dynamic> body =
          jsonDecode(harness.requests.first.body) as Map<String, dynamic>;

      expect(body, <String, dynamic>{
        'name': 'Rahul Sharma',
        'email': testEmail,
        'password': 'secret123',
        'phone': '9876543210',
        'deviceId': testDeviceId,
      });
      // Optional and blank, so deliberately not sent at all.
      expect(body.containsKey('vehicleNumber'), isFalse);
      expect(body.containsKey('bloodGroup'), isFalse);
    });

    test('includes the optional fields when they are filled in', () async {
      final Harness harness = buildHarness(registerThenLogin);

      await harness.service.register(
        RegistrationDetails(
          name: 'Rahul Sharma',
          email: testEmail,
          password: 'secret123',
          phone: '9876543210',
          deviceId: testDeviceId,
          vehicleNumber: ' MH-12-AB-1234 ',
          bloodGroup: 'B+',
        ),
      );

      final Map<String, dynamic> body =
          jsonDecode(harness.requests.first.body) as Map<String, dynamic>;

      expect(body['vehicleNumber'], 'MH-12-AB-1234');
      expect(body['bloodGroup'], 'B+');
    });

    test('an already-registered email surfaces the backend message', () async {
      final Harness harness = buildHarness(
        (_) async => http.Response(
          errorBody(
            'Internal server error: Email already registered: $testEmail',
          ),
          500,
        ),
      );

      await expectLater(
        harness.service.register(details()),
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
                'Email already registered: $testEmail',
              ),
        ),
      );

      expect(harness.requests, hasLength(1), reason: 'no login was attempted');
      expect(harness.sessionStore.current, isNull);
    });

    test(
      'a per-field rejection is passed through with the field names',
      () async {
        final Harness harness = buildHarness(
          (_) async => http.Response(
            errorBody(
              'Validation failed: {phone=Phone must be exactly 10 digits}',
            ),
            400,
          ),
        );

        await expectLater(
          harness.service.register(details()),
          throwsA(
            isA<ApiException>().having(
              (ApiException error) => error.fieldErrors,
              'fieldErrors',
              <String, String>{'phone': 'Phone must be exactly 10 digits'},
            ),
          ),
        );

        expect(harness.sessionStore.current, isNull);
      },
    );

    test('a register response without the driver record is rejected', () async {
      final Harness harness = buildHarness(
        (_) async => http.Response(
          jsonEncode(<String, dynamic>{
            'success': true,
            'message': 'Driver registered successfully',
            'data': null,
          }),
          201,
        ),
      );

      await expectLater(
        harness.service.register(details()),
        throwsA(isA<ApiException>()),
      );

      expect(harness.requests, hasLength(1));
    });
  });

  group('session lifecycle', () {
    test('restoreSession returns the stored session', () async {
      final Harness harness = buildHarness(
        (_) async => http.Response(loginSuccessBody(), 200),
      );

      expect(await harness.service.restoreSession(), isNull);

      await harness.service.login(email: testEmail, password: 'secret123');

      // A fresh service over the same storage stands in for the next launch.
      final AuthService nextLaunch = AuthService(
        apiClient: ApiClient(sessionStore: harness.sessionStore),
        sessionStore: harness.sessionStore,
      );

      expect(await nextLaunch.restoreSession(), isNotNull);
    });

    test('logout clears the session', () async {
      final Harness harness = buildHarness(
        (_) async => http.Response(loginSuccessBody(), 200),
      );

      await harness.service.login(email: testEmail, password: 'secret123');
      expect(harness.service.currentSession, isNotNull);

      await harness.service.logout();

      expect(harness.service.currentSession, isNull);
      expect(harness.sessionStore.current, isNull);
      expect(await harness.service.restoreSession(), isNull);
    });
  });
}
