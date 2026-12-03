import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/screens/home_screen.dart';
import 'package:accident_alert_app/screens/login_screen.dart';
import 'package:accident_alert_app/screens/splash_screen.dart';
import 'package:accident_alert_app/sensors/alert_audio.dart';
import 'package:accident_alert_app/storage/device_id_provider.dart';
import 'package:accident_alert_app/utils/app_config.dart';
import 'package:accident_alert_app/widgets/startup_error_view.dart';

import '../helpers/auth_test_data.dart';

/// Fails the first attempt, then succeeds - models a transient storage error
/// and lets the retry path be exercised.
class _FlakyDeviceIdProvider extends DeviceIdProvider {
  int attempts = 0;

  @override
  Future<String> getOrCreate() async {
    attempts++;
    if (attempts == 1) {
      throw Exception('secure storage unavailable');
    }
    return testDeviceId;
  }
}

/// Advances past the splash's minimum display time and the route animation.
Future<void> _settleNavigation(WidgetTester tester) async {
  await tester.pump(SplashScreen.minimumDisplayTime);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() {
    // Real provider instances talk to this in-memory store.
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  testWidgets('shows the app identity while startup runs', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: SplashScreen(services: AppServices())),
    );

    expect(find.text(AppConfig.appName), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // The splash must stay put for its minimum display time, even though the
    // storage read it waits on finishes almost immediately.
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await _settleNavigation(tester);
  });

  testWidgets('sends a first-time driver to the login screen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: SplashScreen(services: AppServices())),
    );

    await _settleNavigation(tester);

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);

    final LoginScreen screen = tester.widget<LoginScreen>(
      find.byType(LoginScreen),
    );
    expect(screen.deviceId, isNotEmpty);
  });

  testWidgets('restores a saved session instead of asking for a password', (
    WidgetTester tester,
  ) async {
    // Stands in for "the app was signed in when it was last closed".
    //
    // Silent audio because this path lands on the dashboard, which mounts
    // `AccidentPromptHost`; against the real TTS engine its disposal would
    // leave a bounded timeout timer pending past the end of the test.
    final AppServices services = AppServices(alertAudio: SilentAlertAudio());
    await services.sessionStore.save(sampleSession());

    await tester.pumpWidget(
      MaterialApp(home: SplashScreen(services: services)),
    );

    await _settleNavigation(tester);

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);

    final HomeScreen home = tester.widget<HomeScreen>(find.byType(HomeScreen));
    expect(home.session.driverId, testDriverId);
  });

  testWidgets('ignores an expired stored session', (WidgetTester tester) async {
    final AppServices services = AppServices();
    await services.sessionStore.save(
      sampleSession(expiresIn: const Duration(hours: -1)),
    );

    await tester.pumpWidget(
      MaterialApp(home: SplashScreen(services: services)),
    );

    await _settleNavigation(tester);

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);

    // A dead token must not be left on the device to be found again.
    expect(services.sessionStore.current, isNull);
  });

  testWidgets('shows a retry instead of spinning forever when startup fails', (
    WidgetTester tester,
  ) async {
    final _FlakyDeviceIdProvider provider = _FlakyDeviceIdProvider();

    await tester.pumpWidget(
      MaterialApp(
        home: SplashScreen(services: AppServices(deviceIdProvider: provider)),
      ),
    );

    await _settleNavigation(tester);

    expect(find.byType(StartupErrorView), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
    expect(provider.attempts, 1);

    // Retrying now succeeds and continues to the next screen.
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await _settleNavigation(tester);

    expect(provider.attempts, 2);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('sends a driver with a restored session past the login form', (
    WidgetTester tester,
  ) async {
    final AppServices services = AppServices(alertAudio: SilentAlertAudio());
    await services.sessionStore.save(sampleSession(name: 'Restored Driver'));

    await tester.pumpWidget(
      MaterialApp(home: SplashScreen(services: services)),
    );
    await _settleNavigation(tester);

    final HomeScreen home = tester.widget<HomeScreen>(find.byType(HomeScreen));
    expect(home.session.name, 'Restored Driver');
    expect(find.byType(LoginScreen), findsNothing);
  });
}
