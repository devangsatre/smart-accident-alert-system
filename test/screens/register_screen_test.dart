import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/models/auth_session.dart';
import 'package:accident_alert_app/screens/register_screen.dart';
import 'package:accident_alert_app/services/api_endpoints.dart';

import '../helpers/auth_test_data.dart';

/// Hosts the register screen the way the login screen does, so the
/// pop-with-a-session contract can be observed.
class _RegisterHost extends StatefulWidget {
  const _RegisterHost({required this.services});

  final AppServices services;

  @override
  State<_RegisterHost> createState() => _RegisterHostState();
}

class _RegisterHostState extends State<_RegisterHost> {
  AuthSession? session;

  Future<void> _open() async {
    final AuthSession? result = await Navigator.of(context).push<AuthSession>(
      MaterialPageRoute<AuthSession>(
        builder: (_) =>
            RegisterScreen(services: widget.services, deviceId: testDeviceId),
      ),
    );

    if (!mounted) {
      return;
    }
    setState(() => session = result);
  }

  @override
  Widget build(BuildContext context) {
    if (session != null) {
      return const Scaffold(body: Text('popped with a session'));
    }

    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: _open,
          child: const Text('Open register'),
        ),
      ),
    );
  }
}

/// The widget under test plus everything it was wired to.
class RegisterHarness {
  RegisterHarness({
    required this.widget,
    required this.services,
    required this.requests,
  });

  final Widget widget;
  final AppServices services;
  final List<http.Request> requests;
}

RegisterHarness buildHarness(
  Future<http.Response> Function(http.Request request) respond,
) {
  final List<http.Request> requests = <http.Request>[];

  final AppServices services = AppServices(
    httpClient: MockClient((http.Request request) {
      requests.add(request);
      return respond(request);
    }),
  );

  return RegisterHarness(
    widget: MaterialApp(home: _RegisterHost(services: services)),
    services: services,
    requests: requests,
  );
}

/// The register-then-login pair the backend requires.
Future<http.Response> registerThenLogin(http.Request request) async {
  if (request.url.path == ApiEndpoints.register) {
    return http.Response(registerSuccessBody(), 201);
  }
  return http.Response(loginSuccessBody(), 200);
}

/// Pumps past both requests and the route transition.
///
/// Not `pumpAndSettle`: the submit button spins while the requests are in
/// flight, so there is nothing to settle to.
Future<void> settleAfterRegister(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 1));
}

/// Opens the register screen from the host.
Future<void> openRegister(WidgetTester tester) async {
  await tester.tap(find.text('Open register'));
  await tester.pumpAndSettle();
}

/// Scrolls [finder] into view before tapping it.
///
/// The register form is taller than the 800x600 surface a widget test gets by
/// default, so a bare `tap` on the submit button lands outside the viewport
/// and silently does nothing. A driver scrolls to the button first; so does
/// this.
Future<void> tapInView(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}

/// Field order in `RegisterScreen.build`.
const int _name = 0;
const int _email = 1;
const int _phone = 2;
const int _password = 3;
const int _confirm = 4;
const int _vehicle = 5;

Future<void> fillValidForm(
  WidgetTester tester, {
  String name = 'Rahul Sharma',
  String email = testEmail,
  String phone = '9876543210',
  String password = 'secret123',
  String? confirm,
  String vehicle = '',
}) async {
  await tester.enterText(find.byType(TextFormField).at(_name), name);
  await tester.enterText(find.byType(TextFormField).at(_email), email);
  await tester.enterText(find.byType(TextFormField).at(_phone), phone);
  await tester.enterText(find.byType(TextFormField).at(_password), password);
  await tester.enterText(
    find.byType(TextFormField).at(_confirm),
    confirm ?? password,
  );
  await tester.enterText(find.byType(TextFormField).at(_vehicle), vehicle);
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  testWidgets('shows a field for every DriverRegisterRequest property', (
    WidgetTester tester,
  ) async {
    final RegisterHarness harness = buildHarness(registerThenLogin);

    await tester.pumpWidget(harness.widget);
    await openRegister(tester);

    expect(find.text('Create your account'), findsOneWidget);
    expect(find.text('Full name'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Phone number'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Confirm password'), findsOneWidget);
    expect(find.text('Vehicle number (optional)'), findsOneWidget);
    expect(find.text('Blood group (optional)'), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);
  });

  testWidgets('an empty form never reaches the backend', (
    WidgetTester tester,
  ) async {
    final RegisterHarness harness = buildHarness(registerThenLogin);

    await tester.pumpWidget(harness.widget);
    await openRegister(tester);
    await tapInView(tester, find.text('Create account'));
    await tester.pump();

    expect(find.text('Enter your name.'), findsOneWidget);
    expect(find.text('Enter your email.'), findsOneWidget);
    expect(find.text('Enter your phone number.'), findsOneWidget);
    expect(harness.requests, isEmpty);
  });

  testWidgets('a phone number that is not 10 digits is rejected', (
    WidgetTester tester,
  ) async {
    final RegisterHarness harness = buildHarness(registerThenLogin);

    await tester.pumpWidget(harness.widget);
    await openRegister(tester);
    await fillValidForm(tester, phone: '12345');
    await tapInView(tester, find.text('Create account'));
    await tester.pump();

    expect(
      find.text('Enter exactly 10 digits, for example 9876543210.'),
      findsOneWidget,
    );
    expect(harness.requests, isEmpty);
  });

  testWidgets('mismatched passwords are caught before the request', (
    WidgetTester tester,
  ) async {
    final RegisterHarness harness = buildHarness(registerThenLogin);

    await tester.pumpWidget(harness.widget);
    await openRegister(tester);
    await fillValidForm(tester, confirm: 'something-else');
    await tapInView(tester, find.text('Create account'));
    await tester.pump();

    expect(find.text('The two passwords do not match.'), findsOneWidget);
    expect(harness.requests, isEmpty);
  });

  testWidgets('a successful registration pops with a session', (
    WidgetTester tester,
  ) async {
    final RegisterHarness harness = buildHarness(registerThenLogin);

    await tester.pumpWidget(harness.widget);
    await openRegister(tester);
    await fillValidForm(tester);
    await tapInView(tester, find.text('Create account'));
    await settleAfterRegister(tester);

    // Register first, then login - the backend issues no token at register.
    expect(harness.requests, hasLength(2));
    expect(harness.requests.first.url.path, ApiEndpoints.register);
    expect(harness.requests.last.url.path, ApiEndpoints.login);

    expect(find.text('popped with a session'), findsOneWidget);
    expect(harness.services.sessionStore.current, isNotNull);
  });

  testWidgets('the optional fields are sent when the driver fills them in', (
    WidgetTester tester,
  ) async {
    final RegisterHarness harness = buildHarness(registerThenLogin);

    await tester.pumpWidget(harness.widget);
    await openRegister(tester);
    await fillValidForm(tester, vehicle: 'MH-12-AB-1234');

    // Choose a blood group from the dropdown.
    await tapInView(tester, find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('B+').last);
    await tester.pumpAndSettle();

    await tapInView(tester, find.text('Create account'));
    await settleAfterRegister(tester);

    final Map<String, dynamic> body =
        jsonDecode(harness.requests.first.body) as Map<String, dynamic>;

    expect(body['vehicleNumber'], 'MH-12-AB-1234');
    expect(body['bloodGroup'], 'B+');
  });

  testWidgets(
    'an already-registered email is explained and stays on the form',
    (WidgetTester tester) async {
      final RegisterHarness harness = buildHarness(
        (_) async => http.Response(
          errorBody(
            'Internal server error: Email already registered: $testEmail',
          ),
          500,
        ),
      );

      await tester.pumpWidget(harness.widget);
      await openRegister(tester);
      await fillValidForm(tester);
      await tapInView(tester, find.text('Create account'));
      await settleAfterRegister(tester);

      expect(find.text('Email already registered: $testEmail'), findsOneWidget);
      expect(find.byType(RegisterScreen), findsOneWidget);
      expect(harness.services.sessionStore.current, isNull);
    },
  );

  testWidgets('a per-field rejection is shown on the field itself', (
    WidgetTester tester,
  ) async {
    final RegisterHarness harness = buildHarness(
      (_) async => http.Response(
        errorBody('Validation failed: {phone=Phone must be exactly 10 digits}'),
        400,
      ),
    );

    await tester.pumpWidget(harness.widget);
    await openRegister(tester);
    await fillValidForm(tester);
    await tapInView(tester, find.text('Create account'));
    await settleAfterRegister(tester);

    // The validator now returns the backend's wording for that field.
    expect(find.text('Phone must be exactly 10 digits'), findsOneWidget);
    expect(find.byType(RegisterScreen), findsOneWidget);
  });

  testWidgets('Back to sign in returns without a session', (
    WidgetTester tester,
  ) async {
    final RegisterHarness harness = buildHarness(registerThenLogin);

    await tester.pumpWidget(harness.widget);
    await openRegister(tester);
    await tapInView(tester, find.text('Back to sign in'));
    await tester.pumpAndSettle();

    expect(find.byType(RegisterScreen), findsNothing);
    expect(find.text('Open register'), findsOneWidget);
    expect(harness.requests, isEmpty);
  });
}
