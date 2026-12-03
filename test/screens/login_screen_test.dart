import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/screens/home_screen.dart';
import 'package:accident_alert_app/screens/login_screen.dart';
import 'package:accident_alert_app/screens/register_screen.dart';
import 'package:accident_alert_app/sensors/alert_audio.dart';

import '../helpers/auth_test_data.dart';

/// A login screen wired to a fake backend, plus the requests it made.
///
/// Built as a record rather than a small class: it has no behaviour, and a
/// record keeps the harness a plain function instead of a type of its own.
({Widget widget, AppServices services, List<http.Request> requests})
buildHarness(Future<http.Response> Function(http.Request request) respond) {
  final List<http.Request> requests = <http.Request>[];

  // The silent audio layer keeps a successful sign-in testable: landing on the
  // dashboard mounts `AccidentPromptHost`, and the real TTS engine would leave
  // a bounded timeout timer pending past the end of the test.
  final AppServices services = AppServices(
    httpClient: MockClient((http.Request request) {
      requests.add(request);
      return respond(request);
    }),
    alertAudio: SilentAlertAudio(),
  );

  return (
    widget: MaterialApp(
      home: LoginScreen(services: services, deviceId: testDeviceId),
    ),
    services: services,
    requests: requests,
  );
}

/// Pumps past the request and the route transition that follows it.
///
/// Not `pumpAndSettle`: while the request is in flight the submit button shows
/// a `CircularProgressIndicator`, which never settles.
Future<void> settleAfterSubmit(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 1));
}

Future<void> fillCredentials(
  WidgetTester tester, {
  String email = testEmail,
  String password = 'secret123',
}) async {
  await tester.enterText(find.byType(TextFormField).at(0), email);
  await tester.enterText(find.byType(TextFormField).at(1), password);
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  testWidgets('shows the email and password fields', (
    WidgetTester tester,
  ) async {
    final harness = buildHarness(
      (_) async => http.Response(loginSuccessBody(), 200),
    );

    await tester.pumpWidget(harness.widget);

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Create an account'), findsOneWidget);
  });

  testWidgets('an empty form is rejected locally without calling the backend', (
    WidgetTester tester,
  ) async {
    final harness = buildHarness(
      (_) async => http.Response(loginSuccessBody(), 200),
    );

    await tester.pumpWidget(harness.widget);
    await tester.tap(find.text('Sign in'));
    await tester.pump();

    expect(find.text('Enter your email.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    expect(harness.requests, isEmpty);
    expect(find.byType(HomeScreen), findsNothing);
  });

  testWidgets('a malformed email is rejected before any request', (
    WidgetTester tester,
  ) async {
    final harness = buildHarness(
      (_) async => http.Response(loginSuccessBody(), 200),
    );

    await tester.pumpWidget(harness.widget);
    await fillCredentials(tester, email: 'not-an-email');
    await tester.tap(find.text('Sign in'));
    await tester.pump();

    expect(
      find.text('That does not look like an email address.'),
      findsOneWidget,
    );
    expect(harness.requests, isEmpty);
  });

  testWidgets('a short password is rejected before any request', (
    WidgetTester tester,
  ) async {
    final harness = buildHarness(
      (_) async => http.Response(loginSuccessBody(), 200),
    );

    await tester.pumpWidget(harness.widget);
    await fillCredentials(tester, password: '123');
    await tester.tap(find.text('Sign in'));
    await tester.pump();

    expect(find.text('Use at least 6 characters.'), findsOneWidget);
    expect(harness.requests, isEmpty);
  });

  testWidgets('a successful sign-in lands on the home screen', (
    WidgetTester tester,
  ) async {
    final harness = buildHarness(
      (_) async => http.Response(loginSuccessBody(), 200),
    );

    await tester.pumpWidget(harness.widget);
    await fillCredentials(tester);
    await tester.tap(find.text('Sign in'));
    await settleAfterSubmit(tester);

    expect(harness.requests, hasLength(1));
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
    expect(harness.services.sessionStore.current, isNotNull);
  });

  testWidgets('a wrong password shows the backend message and stays put', (
    WidgetTester tester,
  ) async {
    final harness = buildHarness(
      (_) async => http.Response(errorBody('Invalid email or password'), 401),
    );

    await tester.pumpWidget(harness.widget);
    await fillCredentials(tester, password: 'wrongpassword');
    await tester.tap(find.text('Sign in'));
    await settleAfterSubmit(tester);

    expect(find.text('Invalid email or password'), findsOneWidget);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(
      harness.services.sessionStore.current,
      isNull,
      reason: 'a rejected password must not leave a session behind',
    );
  });

  testWidgets('an unreachable backend is explained rather than crashing', (
    WidgetTester tester,
  ) async {
    final harness = buildHarness(
      (_) async => throw http.ClientException('connection refused'),
    );

    await tester.pumpWidget(harness.widget);
    await fillCredentials(tester);
    await tester.tap(find.text('Sign in'));
    await settleAfterSubmit(tester);

    expect(find.textContaining('Could not reach the server'), findsOneWidget);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('the button is disabled and shows progress while submitting', (
    WidgetTester tester,
  ) async {
    final harness = buildHarness(
      (_) async => http.Response(loginSuccessBody(), 200),
    );

    await tester.pumpWidget(harness.widget);
    await fillCredentials(tester);
    await tester.tap(find.text('Sign in'));
    await tester.pump();

    // One frame in, the request is still outstanding.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final FilledButton button = tester.widget<FilledButton>(
      find.byType(FilledButton),
    );
    expect(button.onPressed, isNull, reason: 'a second tap must be impossible');

    await settleAfterSubmit(tester);
  });

  testWidgets('Create an account opens the register screen', (
    WidgetTester tester,
  ) async {
    final harness = buildHarness(
      (_) async => http.Response(loginSuccessBody(), 200),
    );

    await tester.pumpWidget(harness.widget);
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();

    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(find.text('Create your account'), findsOneWidget);
    expect(harness.requests, isEmpty);
  });
}
