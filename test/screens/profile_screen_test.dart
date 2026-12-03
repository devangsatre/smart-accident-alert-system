import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/screens/edit_profile_screen.dart';
import 'package:accident_alert_app/screens/profile_screen.dart';
import 'package:accident_alert_app/services/api_endpoints.dart';

import '../helpers/auth_test_data.dart';
import '../helpers/profile_test_data.dart';

/// The fake backend behind the screen.
///
/// The screen is exercised through the real `DriverProfileService` and
/// `DriverProfileController` - only the socket is faked - so these tests cover
/// the whole read and write path rather than a stubbed-out middle of it.
class ProfileBackend {
  ProfileBackend();

  /// Replies to hand back in order: a `String` (200), a `Map` with `status` and
  /// `body`, or a `ClientException` to throw.
  final List<Object> _replies = <Object>[];

  /// Every request that reached the fake socket.
  final List<http.Request> requests = <http.Request>[];

  /// When set, the next request waits for this before answering.
  Completer<void>? gate;

  void queueBody(String body) => _replies.add(body);

  void queueResponse(int statusCode, String body) =>
      _replies.add(<String, Object>{'status': statusCode, 'body': body});

  void queueTransportFailure() =>
      _replies.add(http.ClientException('connection refused'));

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);

    if (gate != null) {
      await gate!.future;
    }

    final Object reply = _replies.isEmpty
        ? driverProfileBody()
        : _replies.removeAt(0);

    if (reply is http.ClientException) {
      throw reply;
    }

    if (reply is Map<String, Object>) {
      return http.Response(reply['body']! as String, reply['status']! as int);
    }

    return http.Response(reply as String, 200);
  }
}

/// Pumps the profile screen over [backend] as the signed-in driver.
Future<void> pumpProfile(WidgetTester tester, ProfileBackend backend) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final AppServices services = AppServices(
    secureStorage: const FlutterSecureStorage(),
    httpClient: MockClient(backend.handle),
    baseUrl: 'http://10.0.2.2:8081',
  );

  await services.sessionStore.save(sampleSession());

  await tester.pumpWidget(MaterialApp(home: ProfileScreen(services: services)));
}

/// Pumps past the initial read without `pumpAndSettle`, which a spinner blocks.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  testWidgets('shows a spinner until the first read completes', (
    WidgetTester tester,
  ) async {
    final ProfileBackend backend = ProfileBackend()
      ..gate = Completer<void>()
      ..queueBody(driverProfileBody());

    await pumpProfile(tester, backend);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    backend.gate!.complete();
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('shows the signed-in driver\'s details', (
    WidgetTester tester,
  ) async {
    final ProfileBackend backend = ProfileBackend()
      ..queueBody(
        driverProfileBody(
          profile: driverProfileJson(
            name: 'Rahul Sharma',
            phone: '9876543210',
            vehicleNumber: 'MH-12-AB-1234',
            bloodGroup: 'B+',
          ),
        ),
      );

    await pumpProfile(tester, backend);
    await settle(tester);

    // The header, the editable card and the read-only account card.
    //
    // The name appears twice on purpose: once under the avatar as a heading and
    // once as the "Name" row of the details card. Asserting one would fail on
    // correct output, so the count is what is checked.
    expect(find.text('Rahul Sharma'), findsNWidgets(2));
    expect(find.text('9876543210'), findsOneWidget);
    expect(find.text('MH-12-AB-1234'), findsOneWidget);
    expect(find.text('B+'), findsOneWidget);
    expect(find.text(testEmail), findsWidgets);
    expect(find.text(testDeviceId), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
  });

  testWidgets('an unset optional field reads as "Not provided"', (
    WidgetTester tester,
  ) async {
    final ProfileBackend backend = ProfileBackend()
      ..queueBody(
        driverProfileBody(
          profile: driverProfileJson(vehicleNumber: null, bloodGroup: null),
        ),
      );

    await pumpProfile(tester, backend);
    await settle(tester);

    expect(find.text('Not provided'), findsNWidgets(2));
  });

  testWidgets('reads /api/driver/me with a token and no driver id', (
    WidgetTester tester,
  ) async {
    final ProfileBackend backend = ProfileBackend();

    await pumpProfile(tester, backend);
    await settle(tester);

    final http.Request request = backend.requests.single;
    expect(request.method, 'GET');
    expect(request.url.path, ApiEndpoints.driverProfile);
    expect(request.url.queryParameters, isEmpty);
    expect(request.headers['Authorization'], startsWith('Bearer '));
  });

  testWidgets('a failed load explains itself and offers a retry', (
    WidgetTester tester,
  ) async {
    final ProfileBackend backend = ProfileBackend()
      ..queueResponse(500, errorBody('Could not read your profile'))
      ..queueBody(driverProfileBody());

    await pumpProfile(tester, backend);
    await settle(tester);

    expect(find.text('Could not load your profile'), findsOneWidget);
    expect(find.text('Could not read your profile'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await settle(tester);

    expect(backend.requests, hasLength(2));
    // Avatar heading plus the "Name" row.
    expect(find.text('Rahul Sharma'), findsNWidgets(2));
  });

  testWidgets('a rejected token says to sign in rather than offering a retry', (
    WidgetTester tester,
  ) async {
    final ProfileBackend backend = ProfileBackend()
      ..queueResponse(401, errorBody('Unauthorized'));

    await pumpProfile(tester, backend);
    await settle(tester);

    expect(find.text('Could not load your profile'), findsOneWidget);
    // Retrying a 401 cannot work, so the button is not offered.
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('an unreachable backend is explained rather than crashing', (
    WidgetTester tester,
  ) async {
    final ProfileBackend backend = ProfileBackend()..queueTransportFailure();

    await pumpProfile(tester, backend);
    await settle(tester);

    expect(find.text('Could not load your profile'), findsOneWidget);
    expect(find.textContaining('Could not reach the server'), findsOneWidget);
  });

  testWidgets('the edit button opens the form', (WidgetTester tester) async {
    final ProfileBackend backend = ProfileBackend();

    await pumpProfile(tester, backend);
    await settle(tester);

    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();

    expect(find.byType(EditProfileScreen), findsOneWidget);
  });
}
