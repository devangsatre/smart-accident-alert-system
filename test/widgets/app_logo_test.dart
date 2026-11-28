import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/utils/app_config.dart';
import 'package:accident_alert_app/widgets/app_logo.dart';

void main() {
  testWidgets('AppLogo shows the app name and the shield icon', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AppLogo())),
    );

    expect(find.text(AppConfig.appName), findsOneWidget);
    expect(find.byIcon(Icons.health_and_safety), findsOneWidget);
  });
}
