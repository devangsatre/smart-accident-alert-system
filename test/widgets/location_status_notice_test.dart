import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/location_status.dart';
import 'package:accident_alert_app/widgets/location_status_notice.dart';

/// Records which callback the notice invoked.
class Callbacks {
  int retries = 0;
  int settingsOpened = 0;
}

/// Wraps the notice in the minimum a widget test needs.
Future<Callbacks> pumpNotice(
  WidgetTester tester, {
  required LocationStatus status,
}) async {
  final Callbacks callbacks = Callbacks();

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: LocationStatusNotice(
          status: status,
          onRetry: () => callbacks.retries++,
          onOpenSettings: () => callbacks.settingsOpened++,
        ),
      ),
    ),
  );

  return callbacks;
}

void main() {
  testWidgets('denied words the problem and offers to ask again', (
    WidgetTester tester,
  ) async {
    await pumpNotice(tester, status: LocationStatus.denied);

    expect(find.text('Location permission needed'), findsOneWidget);
    expect(find.text('Allow location'), findsOneWidget);
    // Nothing points at the OS settings page for a permission the platform
    // will still prompt for.
    expect(find.text('Open settings'), findsNothing);
  });

  testWidgets('denied retries through the callback', (
    WidgetTester tester,
  ) async {
    final Callbacks callbacks = await pumpNotice(
      tester,
      status: LocationStatus.denied,
    );

    await tester.tap(find.text('Allow location'));

    expect(callbacks.retries, 1);
    expect(callbacks.settingsOpened, 0);
  });

  testWidgets('permanently denied leads with the settings route', (
    WidgetTester tester,
  ) async {
    await pumpNotice(tester, status: LocationStatus.deniedForever);

    expect(find.text('Location is blocked'), findsOneWidget);
    // The primary action is settings, not a retry that would do nothing.
    expect(find.text('Open settings'), findsOneWidget);
    expect(find.text('I have changed it - try again'), findsOneWidget);
  });

  testWidgets('permanently denied opens settings through the callback', (
    WidgetTester tester,
  ) async {
    final Callbacks callbacks = await pumpNotice(
      tester,
      status: LocationStatus.deniedForever,
    );

    await tester.tap(find.text('Open settings'));

    expect(callbacks.settingsOpened, 1);
    expect(callbacks.retries, 0);
  });

  testWidgets('permanently denied can still retry once the driver is back', (
    WidgetTester tester,
  ) async {
    final Callbacks callbacks = await pumpNotice(
      tester,
      status: LocationStatus.deniedForever,
    );

    await tester.tap(find.text('I have changed it - try again'));

    expect(callbacks.retries, 1);
  });

  testWidgets('a disabled location service is its own message', (
    WidgetTester tester,
  ) async {
    await pumpNotice(tester, status: LocationStatus.serviceDisabled);

    expect(find.text('Location services are off'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('no fix is its own message', (WidgetTester tester) async {
    await pumpNotice(tester, status: LocationStatus.unavailable);

    expect(find.text('No GPS signal'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('every message points the driver at the retry button', (
    WidgetTester tester,
  ) async {
    final Callbacks callbacks = await pumpNotice(
      tester,
      status: LocationStatus.serviceDisabled,
    );

    await tester.tap(find.text('Try again'));

    expect(callbacks.retries, 1);
  });
}
