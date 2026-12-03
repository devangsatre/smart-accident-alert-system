import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/accident_history_entry.dart';
import 'package:accident_alert_app/widgets/accident_history_card.dart';
import 'package:accident_alert_app/widgets/accident_status_chip.dart';
import 'package:accident_alert_app/widgets/severity_badge.dart';

import '../helpers/accident_test_data.dart';

/// Pumps [child] inside a narrow phone frame.
///
/// 360 px wide is narrower than the 800 px default surface, which is the point:
/// a history card with two badges and a long address is exactly the case a
/// fixed `Row` would overflow on, so the surface has to be able to catch it.
Future<void> pumpCard(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    ),
  );
}

/// An entry built from the backend fixture shape.
AccidentHistoryEntry buildEntry([Map<String, dynamic>? json]) {
  return AccidentHistoryEntry.fromJson(json ?? accidentHistoryRowJson())!;
}

void main() {
  testWidgets('shows the date, the badges and the facts it was given', (
    WidgetTester tester,
  ) async {
    final AccidentHistoryEntry entry = buildEntry(
      accidentHistoryRowJson(
        severity: 'HIGH',
        status: 'ALERT_SENT',
        impactMagnitude: 18.6,
        locationAddress: 'Jalna Road, Aurangabad',
      ),
    );

    await pumpCard(tester, AccidentHistoryCard(entry: entry, onTap: () {}));

    expect(find.text('19 Sep 2026, 17:00'), findsOneWidget);
    expect(find.byType(SeverityBadge), findsOneWidget);
    expect(find.byType(AccidentStatusChip), findsOneWidget);
    expect(find.text('Impact 18.60 G'), findsOneWidget);
    expect(find.text('Jalna Road, Aurangabad'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a timestamp-less row says so instead of inventing a time', (
    WidgetTester tester,
  ) async {
    await pumpCard(
      tester,
      AccidentHistoryCard(
        entry: buildEntry(accidentHistoryRowJson(detectedAt: null)),
        onTap: () {},
      ),
    );

    expect(find.text('Accident #42 - time not recorded'), findsOneWidget);
  });

  testWidgets('omits facts the backend did not send', (
    WidgetTester tester,
  ) async {
    // The dangerous alternative is rendering "0.00 G" or "Unknown" on a row
    // where the server simply recorded nothing.
    await pumpCard(
      tester,
      AccidentHistoryCard(
        entry: buildEntry(
          accidentHistoryRowJson(
            severity: null,
            status: null,
            impactMagnitude: null,
            locationAddress: null,
            latitude: null,
            longitude: null,
          ),
        ),
        onTap: () {},
      ),
    );

    expect(find.byType(SeverityBadge), findsNothing);
    expect(find.byType(AccidentStatusChip), findsNothing);
    expect(find.textContaining(' G'), findsNothing);
    expect(find.textContaining('Unknown'), findsNothing);
  });

  testWidgets('falls back to coordinates when there is no address', (
    WidgetTester tester,
  ) async {
    await pumpCard(
      tester,
      AccidentHistoryCard(
        entry: buildEntry(accidentHistoryRowJson(locationAddress: null)),
        onTap: () {},
      ),
    );

    expect(find.text('19.876200, 75.343300'), findsOneWidget);
  });

  testWidgets('the whole card opens the detail screen', (
    WidgetTester tester,
  ) async {
    int taps = 0;

    await pumpCard(
      tester,
      AccidentHistoryCard(entry: buildEntry(), onTap: () => taps++),
    );

    await tester.tap(find.byType(AccidentHistoryCard));
    await tester.pump();

    expect(taps, 1);
  });

  testWidgets('does not overflow on a narrow screen with a long address', (
    WidgetTester tester,
  ) async {
    await pumpCard(
      tester,
      AccidentHistoryCard(
        entry: buildEntry(
          accidentHistoryRowJson(
            status: 'CONFIRMING',
            locationAddress:
                'Jalna Road, near the bus depot, Aurangabad, Maharashtra '
                '431001, India',
          ),
        ),
        onTap: () {},
      ),
    );

    expect(
      tester.takeException(),
      isNull,
      reason: 'Wrap, not Row, is what keeps two badges from overflowing',
    );
  });
}
