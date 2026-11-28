import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/screens/accident_monitor_screen.dart';
import 'package:accident_alert_app/screens/emergency_contacts_screen.dart';
import 'package:accident_alert_app/screens/home_screen.dart';
import 'package:accident_alert_app/screens/location_screen.dart';
import 'package:accident_alert_app/screens/login_screen.dart';
import 'package:accident_alert_app/sensors/location_source.dart';
import 'package:accident_alert_app/utils/app_config.dart';

import '../helpers/auth_test_data.dart';
import '../helpers/fake_location_source.dart';

/// Wraps the dashboard the way the login screen would.
///
/// [respond] backs the screens the dashboard can open, so a navigation test
/// never reaches the network. [locationSource] backs the Location screen the
/// same way: GPS is a platform channel a widget test cannot reach, so the
/// destination that now opens real coordinates is given a fake instead.
Future<AppServices> _pumpHome(
  WidgetTester tester, {
  Future<http.Response> Function(http.Request request)? respond,
  LocationSource? locationSource,
}) async {
  final AppServices services = respond == null
      ? AppServices(locationSource: locationSource)
      : AppServices(
          httpClient: MockClient(respond),
          locationSource: locationSource,
        );

  await services.sessionStore.save(sampleSession());

  await tester.pumpWidget(
    MaterialApp(
      home: HomeScreen(
        services: services,
        deviceId: testDeviceId,
        session: sampleSession(),
      ),
    ),
  );

  return services;
}

/// Scrolls [finder] into view before tapping it.
///
/// The dashboard is taller than the 800x600 surface a widget test gets by
/// default, so a bare `tap` on a lower tile lands outside the viewport and
/// silently does nothing - the same reason the register-screen tests scroll.
Future<void> tapInView(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}

/// Pumps past a route transition and the request the new screen makes.
///
/// Not `pumpAndSettle`: the contacts screen shows a `CircularProgressIndicator`
/// while its request is in flight, and that never settles.
Future<void> settleAfterNavigation(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  testWidgets('shows the configured backend base URL', (
    WidgetTester tester,
  ) async {
    await _pumpHome(tester);

    expect(find.text(AppConfig.apiBaseUrl), findsOneWidget);
  });

  testWidgets('shows the signed-in driver', (WidgetTester tester) async {
    await _pumpHome(tester);

    expect(find.text('Rahul Sharma'), findsOneWidget);
    expect(find.text(testEmail), findsOneWidget);
    expect(find.text(testDriverId.toString()), findsOneWidget);
  });

  testWidgets('shows the device id it was given', (WidgetTester tester) async {
    await _pumpHome(tester);

    final SelectableText deviceIdText = tester.widget<SelectableText>(
      find.byType(SelectableText),
    );

    expect(deviceIdText.data, testDeviceId);
  });

  testWidgets('offers an entry point for every destination', (
    WidgetTester tester,
  ) async {
    await _pumpHome(tester);

    expect(find.text('Accident monitoring'), findsOneWidget);
    expect(find.text('Emergency contacts'), findsOneWidget);
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Accident history'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
  });

  testWidgets('a destination built in a later phase says so', (
    WidgetTester tester,
  ) async {
    await _pumpHome(tester);

    // Profile, not Accident monitoring: monitoring became a real screen in
    // Phase 6, so it is no longer an example of a destination that has not
    // been built. Profile still routes to the placeholder.
    await tapInView(tester, find.text('Profile'));
    await tester.pumpAndSettle();

    expect(find.text('Not built yet'), findsOneWidget);
    expect(find.text('Planned for Phase 5'), findsOneWidget);
  });

  testWidgets(
    'the accident monitoring entry point opens the monitoring screen',
    (WidgetTester tester) async {
      await _pumpHome(tester);

      await tapInView(tester, find.text('Accident monitoring'));
      await tester.pumpAndSettle();

      expect(find.byType(AccidentMonitorScreen), findsOneWidget);
    },
  );

  testWidgets('the location entry point opens the location screen', (
    WidgetTester tester,
  ) async {
    final FakeLocationSource source = FakeLocationSource();

    await _pumpHome(tester, locationSource: source);

    await tapInView(tester, find.text('Location'));
    // Not `pumpAndSettle`: the screen shows a spinner while it checks the
    // status and takes its first fix, and a spinner never settles.
    await settleAfterNavigation(tester);

    expect(find.byType(LocationScreen), findsOneWidget);
    expect(source.checkStatusCalls, 1);
    expect(find.text('Current position'), findsOneWidget);
    expect(find.text('19.876200, 75.343300'), findsOneWidget);
  });

  testWidgets('the emergency contacts entry point opens the contacts screen', (
    WidgetTester tester,
  ) async {
    await _pumpHome(
      tester,
      respond: (http.Request request) async =>
          http.Response(emergencyContactListBody(), 200),
    );

    await tapInView(tester, find.text('Emergency contacts'));
    await settleAfterNavigation(tester);

    expect(find.byType(EmergencyContactsScreen), findsOneWidget);
    expect(find.text('No emergency contacts yet'), findsOneWidget);
  });

  testWidgets('signing out clears the session and returns to login', (
    WidgetTester tester,
  ) async {
    final AppServices services = await _pumpHome(tester);
    expect(services.sessionStore.current, isNotNull);

    // The screen scrolls, and the sign-out button sits below the fold, so
    // scroll it in first - which is what a driver does too.
    await tapInView(tester, find.text('Sign out'));
    await tester.pump();

    // Let the storage delete and the route change complete.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(services.sessionStore.current, isNull);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
  });
}
