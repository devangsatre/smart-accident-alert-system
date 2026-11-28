import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/models/location_status.dart';
import 'package:accident_alert_app/screens/location_screen.dart';
import 'package:accident_alert_app/sensors/location_source.dart';
import 'package:accident_alert_app/widgets/location_fix_card.dart';
import 'package:accident_alert_app/widgets/location_status_notice.dart';

import '../helpers/fake_location_source.dart';

/// The widget under test plus the fake GPS behind it.
class LocationHarness {
  LocationHarness({required this.widget, required this.source});

  final Widget widget;
  final FakeLocationSource source;
}

/// Builds the screen with a fake source, so no platform channel is touched.
LocationHarness buildHarness({LocationStatus? status}) {
  final FakeLocationSource source = FakeLocationSource();
  if (status != null) {
    source.status = status;
  }

  return LocationHarness(
    widget: MaterialApp(
      home: LocationScreen(services: AppServices(locationSource: source)),
    ),
    source: source,
  );
}

/// Pumps past the status check and the first fix.
///
/// Not `pumpAndSettle`: while the screen is busy it shows a
/// `CircularProgressIndicator`, which never settles.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  testWidgets('shows a spinner while it works out where the driver is', (
    WidgetTester tester,
  ) async {
    final LocationHarness harness = buildHarness();

    await tester.pumpWidget(harness.widget);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await settle(tester);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a granted permission shows the coordinates', (
    WidgetTester tester,
  ) async {
    final LocationHarness harness = buildHarness();

    await tester.pumpWidget(harness.widget);
    await settle(tester);

    expect(find.byType(LocationFixCard), findsOneWidget);
    expect(find.text('Current position'), findsOneWidget);
    expect(find.text('19.876200, 75.343300'), findsOneWidget);
    expect(harness.source.fixCalls, 1);
  });

  testWidgets('the refresh button takes a fresh fix', (
    WidgetTester tester,
  ) async {
    final LocationHarness harness = buildHarness();

    await tester.pumpWidget(harness.widget);
    await settle(tester);

    expect(harness.source.fixCalls, 1);

    await tester.tap(find.text('Take position again'));
    await settle(tester);

    expect(harness.source.fixCalls, 2);
  });

  testWidgets('denied permission explains itself and offers to ask again', (
    WidgetTester tester,
  ) async {
    final LocationHarness harness = buildHarness(status: LocationStatus.denied);

    await tester.pumpWidget(harness.widget);
    await settle(tester);

    expect(find.byType(LocationStatusNotice), findsOneWidget);
    expect(find.text('Location permission needed'), findsOneWidget);

    // A denied permission must not have attempted a fix.
    expect(harness.source.fixCalls, 0);
    expect(harness.source.requestPermissionCalls, 0);

    await tester.tap(find.text('Allow location'));
    await settle(tester);

    expect(harness.source.requestPermissionCalls, 1);
  });

  testWidgets('a granted retry after a denial reaches the coordinates', (
    WidgetTester tester,
  ) async {
    final LocationHarness harness = buildHarness(status: LocationStatus.denied);

    await tester.pumpWidget(harness.widget);
    await settle(tester);

    // The driver grants it on the retry.
    harness.source.status = LocationStatus.granted;

    await tester.tap(find.text('Allow location'));
    await settle(tester);

    expect(find.byType(LocationStatusNotice), findsNothing);
    expect(find.text('Current position'), findsOneWidget);
    expect(harness.source.fixCalls, 1);
  });

  testWidgets('permanently denied sends the driver to the OS settings', (
    WidgetTester tester,
  ) async {
    final LocationHarness harness = buildHarness(
      status: LocationStatus.deniedForever,
    );

    await tester.pumpWidget(harness.widget);
    await settle(tester);

    expect(find.text('Location is blocked'), findsOneWidget);
    expect(find.text('Open settings'), findsOneWidget);

    await tester.tap(find.text('Open settings'));
    await tester.pump();

    expect(harness.source.openAppSettingsCalls, 1);
  });

  testWidgets('a disabled location service is explained, not retried blindly', (
    WidgetTester tester,
  ) async {
    final LocationHarness harness = buildHarness(
      status: LocationStatus.serviceDisabled,
    );

    await tester.pumpWidget(harness.widget);
    await settle(tester);

    expect(find.text('Location services are off'), findsOneWidget);
    expect(find.byType(LocationStatusNotice), findsOneWidget);
    expect(harness.source.fixCalls, 0);
  });

  testWidgets('a failed fix is explained in place, with a retry', (
    WidgetTester tester,
  ) async {
    final LocationHarness harness = buildHarness();
    harness.source.fixError = const LocationUnavailableException(
      'No GPS fix arrived in time.',
    );

    await tester.pumpWidget(harness.widget);
    await settle(tester);

    expect(find.text('No position'), findsOneWidget);
    expect(find.text('No GPS fix arrived in time.'), findsOneWidget);
    expect(find.text('Take position'), findsOneWidget);

    // The retry now succeeds, using the fix the source holds.
    harness.source.fixError = null;

    await tester.tap(find.text('Take position'));
    await settle(tester);

    expect(find.text('Current position'), findsOneWidget);
    expect(find.text('19.876200, 75.343300'), findsOneWidget);
  });
}
