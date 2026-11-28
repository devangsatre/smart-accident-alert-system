import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/main.dart';
import 'package:accident_alert_app/screens/splash_screen.dart';
import 'package:accident_alert_app/utils/app_config.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  testWidgets('app shell applies the title, Material 3 theme and splash', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(AccidentAlertApp(services: AppServices()));

    final MaterialApp app = tester.widget<MaterialApp>(
      find.byType(MaterialApp),
    );

    expect(app.title, AppConfig.appName);
    expect(app.theme?.useMaterial3, isTrue);
    expect(find.byType(SplashScreen), findsOneWidget);

    // Let the splash finish so the test leaves no pending timers behind.
    await tester.pump(SplashScreen.minimumDisplayTime);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  });
}
