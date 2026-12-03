import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/screens/accident_history_screen.dart';
import 'package:accident_alert_app/screens/accident_monitor_screen.dart';
import 'package:accident_alert_app/screens/emergency_contacts_screen.dart';
import 'package:accident_alert_app/screens/feature_placeholder_screen.dart';
import 'package:accident_alert_app/screens/home_screen.dart';
import 'package:accident_alert_app/screens/location_screen.dart';
import 'package:accident_alert_app/screens/login_screen.dart';
import 'package:accident_alert_app/screens/profile_screen.dart';
import 'package:accident_alert_app/sensors/alert_audio.dart';
import 'package:accident_alert_app/sensors/location_source.dart';
import 'package:accident_alert_app/utils/app_config.dart';

import '../helpers/accident_test_data.dart';
import '../helpers/auth_test_data.dart';
import '../helpers/fake_location_source.dart';
import '../helpers/profile_test_data.dart';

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
  // `alertAudio` is silent in every dashboard test on purpose. The dashboard is
  // wrapped in `AccidentPromptHost`, whose disposal asks the audio layer to be
  // quiet; against the real `flutter_tts` engine that request is bounded by a
  // 1.5 s timeout timer, which outlives the widget tree and trips the
  // framework's pending-timer check. `SilentAlertAudio` records the same calls
  // without touching a platform channel - which is what `AppServices` documents
  // it is for.
  final AppServices services = respond == null
      ? AppServices(
          locationSource: locationSource,
          alertAudio: SilentAlertAudio(),
        )
      : AppServices(
          httpClient: MockClient(respond),
          locationSource: locationSource,
          alertAudio: SilentAlertAudio(),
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

  testWidgets(
    'the profile entry point opens the real profile screen, not the placeholder',
    (WidgetTester tester) async {
      // Phase 5.4 replaced the last placeholder on this dashboard. The tile is
      // what a driver actually taps, so the assertion has to start here: a
      // correct `ProfileScreen` that nothing routed to would leave the
      // placeholder as the only thing reachable.
      await _pumpHome(
        tester,
        respond: (http.Request request) async =>
            http.Response(driverProfileBody(), 200),
      );

      await tapInView(tester, find.text('Profile'));
      await settleAfterNavigation(tester);

      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(find.byType(FeaturePlaceholderScreen), findsNothing);
      expect(find.text('Not built yet'), findsNothing);

      // The type alone is not enough: a screen that mounted but rendered a
      // stand-in body would still pass the checks above. These two values come
      // only from the record `GET /api/driver/me` returned, so seeing them
      // proves the real profile rendered rather than whatever the session
      // already held.
      expect(find.text('9876543210'), findsOneWidget);
      expect(find.text('MH-12-AB-1234'), findsOneWidget);
    },
  );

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

  testWidgets('the accident history entry point opens the real history screen, '
      'not the placeholder', (WidgetTester tester) async {
    // Phase 5.3 replaced the Phase 1 placeholder for this destination. The
    // dashboard tile is what a driver actually taps, so the assertion has to
    // run from here: a correct `AccidentHistoryScreen` that nothing routes
    // to would still leave the placeholder on screen.
    await _pumpHome(
      tester,
      respond: (http.Request request) async =>
          http.Response(accidentHistoryBody(), 200),
    );

    await tapInView(tester, find.text('Accident history'));
    await settleAfterNavigation(tester);

    expect(find.byType(AccidentHistoryScreen), findsOneWidget);
    expect(find.byType(FeaturePlaceholderScreen), findsNothing);
    expect(find.text('Not built yet'), findsNothing);

    // The type alone is not enough: a screen that mounted but rendered a
    // stand-in body would still pass the checks above. The count line is built
    // from the rows the history call returned, so seeing it proves the real
    // list rendered from the backend response - and the row's own address
    // proves the card, not just the screen, is on screen.
    expect(find.text('1 accident on record'), findsOneWidget);
    expect(find.text('Jalna Road, Aurangabad'), findsOneWidget);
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

  testWidgets('signing out forgets the last known position', (
    WidgetTester tester,
  ) async {
    // The fake matters: the real source goes through a platform channel that
    // never answers in a widget test, so taking a fix would hang instead of
    // exercising the sign-out path.
    final AppServices services = await _pumpHome(
      tester,
      locationSource: FakeLocationSource(),
    );

    // Stands in for a fix having been taken on the Location screen: the cached
    // position is the previous driver's whereabouts, and it must not outlive
    // their session on a shared phone.
    await services.locationService.takeFix();
    expect(services.locationService.latestFix, isNotNull);

    await tapInView(tester, find.text('Sign out'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(services.locationService.latestFix, isNull);
    expect(services.locationService.hasFix, isFalse);
  });
}
