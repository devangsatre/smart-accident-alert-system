import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/screens/home_placeholder_screen.dart';
import 'package:accident_alert_app/screens/login_screen.dart';
import 'package:accident_alert_app/utils/app_config.dart';

import '../helpers/auth_test_data.dart';

/// Wraps the screen the way the login screen would.
Future<AppServices> _pumpHome(WidgetTester tester) async {
  final AppServices services = AppServices();
  await services.sessionStore.save(sampleSession());

  await tester.pumpWidget(
    MaterialApp(
      home: HomePlaceholderScreen(
        services: services,
        deviceId: testDeviceId,
        session: sampleSession(),
      ),
    ),
  );

  return services;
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

  testWidgets('signing out clears the session and returns to login', (
    WidgetTester tester,
  ) async {
    final AppServices services = await _pumpHome(tester);
    expect(services.sessionStore.current, isNotNull);

    // The screen scrolls, and the sign-out button sits below the fold on the
    // 800x600 surface a widget test gets by default, so scroll it in first -
    // which is what a driver does too.
    await tester.ensureVisible(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pump();

    // Let the storage delete and the route change complete.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(services.sessionStore.current, isNull);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(HomePlaceholderScreen), findsNothing);
  });
}
