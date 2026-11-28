import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/location_sample.dart';
import 'package:accident_alert_app/widgets/location_fix_card.dart';

import '../helpers/fake_location_source.dart';

/// Records the taps the card's controls received.
class Callbacks {
  int retries = 0;
  int trackingToggles = 0;
}

/// Wraps the card in the minimum a widget test needs.
Future<Callbacks> pumpCard(
  WidgetTester tester, {
  LocationSample? fix,
  String? errorMessage,
  bool isTracking = false,
}) async {
  final Callbacks callbacks = Callbacks();

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: LocationFixCard(
          fix: fix,
          errorMessage: errorMessage,
          isTracking: isTracking,
          onToggleTracking: () => callbacks.trackingToggles++,
          onRetry: () => callbacks.retries++,
        ),
      ),
    ),
  );

  return callbacks;
}

void main() {
  testWidgets('with no fix and no error it explains what to do next', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester);

    expect(find.text('Position'), findsOneWidget);
    expect(find.text('Take position'), findsOneWidget);
    expect(find.text('Current position'), findsNothing);
  });

  testWidgets('a fix shows every coordinate at six decimals', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, fix: sampleLocationSample());

    expect(find.text('Current position'), findsOneWidget);
    expect(find.text('19.876200, 75.343300'), findsOneWidget);
  });

  testWidgets('a fix shows a selectable maps link', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, fix: sampleLocationSample());

    expect(
      find.text('https://maps.google.com/?q=19.8762,75.3433'),
      findsOneWidget,
    );
  });

  testWidgets('a fix reports its accuracy', (WidgetTester tester) async {
    await pumpCard(tester, fix: sampleLocationSample(accuracyMeters: 5));

    expect(find.text('5 m'), findsOneWidget);
    expect(find.textContaining('poor'), findsNothing);
  });

  testWidgets('a poor fix is labelled as approximate', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, fix: sampleLocationSample(accuracyMeters: 250));

    expect(find.textContaining('250 m'), findsOneWidget);
    expect(find.textContaining('poor, treat as approximate'), findsOneWidget);
  });

  testWidgets('an unreported accuracy says so rather than showing 0', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, fix: sampleLocationSample(accuracyMeters: null));

    expect(find.text('Not reported by this device'), findsWidgets);
  });

  testWidgets('a missing speed says so rather than showing zero', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, fix: sampleLocationSample(speedKmh: null));

    expect(find.text('Not reported by this device'), findsWidgets);
  });

  testWidgets('a reported speed is rendered in km/h', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, fix: sampleLocationSample(speedKmh: 45.5));

    expect(find.text('45.5 km/h'), findsOneWidget);
  });

  testWidgets('the recorded time is rendered as HH:MM:SS', (
    WidgetTester tester,
  ) async {
    await pumpCard(
      tester,
      fix: sampleLocationSample(capturedAt: DateTime(2026, 9, 19, 17, 4, 32)),
    );

    expect(find.text('17:04:32'), findsOneWidget);
  });

  testWidgets('"take position again" calls onRetry', (
    WidgetTester tester,
  ) async {
    final Callbacks callbacks = await pumpCard(
      tester,
      fix: sampleLocationSample(),
    );

    await tester.tap(find.text('Take position again'));

    expect(callbacks.retries, 1);
  });

  testWidgets('the tracking switch reflects its state and reports toggles', (
    WidgetTester tester,
  ) async {
    final Callbacks callbacks = await pumpCard(
      tester,
      fix: sampleLocationSample(),
      isTracking: true,
    );

    final SwitchListTile toggle = tester.widget<SwitchListTile>(
      find.byType(SwitchListTile),
    );
    expect(toggle.value, isTrue);

    await tester.tap(find.text('Keep updating'));

    expect(callbacks.trackingToggles, 1);
  });

  testWidgets('a failure explains itself and offers a retry', (
    WidgetTester tester,
  ) async {
    final Callbacks callbacks = await pumpCard(
      tester,
      errorMessage: 'No GPS fix arrived in time.',
    );

    expect(find.text('No position'), findsOneWidget);
    expect(find.text('No GPS fix arrived in time.'), findsOneWidget);

    await tester.tap(find.text('Take position'));

    expect(callbacks.retries, 1);
  });

  testWidgets('a failure outranks a stale fix', (WidgetTester tester) async {
    // The screen clears the failure on success, but the card must prefer the
    // error when both are somehow present, so a stale fix is never shown as
    // current.
    await pumpCard(
      tester,
      fix: sampleLocationSample(),
      errorMessage: 'No GPS fix arrived in time.',
    );

    expect(find.text('No position'), findsOneWidget);
    expect(find.text('Current position'), findsNothing);
  });
}
