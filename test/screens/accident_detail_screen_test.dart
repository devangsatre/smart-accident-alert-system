import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/accident_history_entry.dart';
import 'package:accident_alert_app/screens/accident_detail_screen.dart';
import 'package:accident_alert_app/widgets/accident_location_map.dart';
import 'package:accident_alert_app/widgets/accident_status_chip.dart';
import 'package:accident_alert_app/widgets/severity_badge.dart';

import '../helpers/accident_test_data.dart';
import '../helpers/offline_tile_provider.dart';

/// A tall, narrow surface so the whole detail page lays out in one pass.
///
/// The page is a `ListView`, and a section that never gets laid out cannot be
/// asserted on - nor would a 0-height map prove anything.
Future<void> pumpDetail(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(420, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(MaterialApp(home: child));
}

/// Builds the page for a row from the backend fixture shape.
AccidentDetailScreen buildDetail([Map<String, dynamic>? json]) {
  return AccidentDetailScreen(
    entry: AccidentHistoryEntry.fromJson(json ?? accidentHistoryRowJson())!,
    // The map would otherwise fetch real tiles, which a widget test cannot do.
    tileProvider: OfflineTileProvider(),
  );
}

void main() {
  testWidgets('every section is present for a fully recorded accident', (
    WidgetTester tester,
  ) async {
    await pumpDetail(
      tester,
      buildDetail(
        accidentHistoryRowJson(
          severity: 'HIGH',
          status: 'ALERT_SENT',
          impactMagnitude: 18.6,
          alertSent: true,
          alertSentAt: '2026-09-19T17:00:06',
          resolvedAt: '2026-09-19T17:02:00',
          locationAddress: 'Jalna Road, Aurangabad',
          notes: 'Ambulance dispatched.',
        ),
      ),
    );

    expect(find.text('Accident #42'), findsOneWidget);

    // Summary.
    expect(find.byType(SeverityBadge), findsOneWidget);
    expect(find.byType(AccidentStatusChip), findsOneWidget);

    // Sections.
    expect(find.text('When'), findsOneWidget);
    expect(find.text('Impact'), findsOneWidget);
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Outcome'), findsOneWidget);
    expect(find.text('Note from the system'), findsOneWidget);

    // Values.
    expect(find.text('19 Sep 2026, 17:02'), findsOneWidget);
    expect(find.text('2 min'), findsOneWidget);
    expect(find.text('18.60 G'), findsOneWidget);
    expect(find.text('Jalna Road, Aurangabad'), findsOneWidget);
    expect(find.text('19.876200, 75.343300'), findsOneWidget);
    expect(find.text('Ambulance dispatched.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a recorded position draws the map, with attribution', (
    WidgetTester tester,
  ) async {
    await pumpDetail(tester, buildDetail());

    expect(find.byType(AccidentLocationMap), findsOneWidget);
    expect(find.text('\u00a9 OpenStreetMap'), findsOneWidget);
    expect(
      find.textContaining('This is where the app recorded the accident'),
      findsOneWidget,
    );
  });

  testWidgets('the address is stated once, not again over the map', (
    WidgetTester tester,
  ) async {
    // The stored address belongs to the Location card's labelled row. It used
    // to be drawn a second time as the map's caption, which reads as a
    // rendering fault rather than as emphasis.
    await pumpDetail(
      tester,
      buildDetail(
        accidentHistoryRowJson(locationAddress: 'Jalna Road, Aurangabad'),
      ),
    );

    expect(find.text('Jalna Road, Aurangabad'), findsOneWidget);
  });

  testWidgets('no coordinates means no map pointing nowhere', (
    WidgetTester tester,
  ) async {
    await pumpDetail(
      tester,
      buildDetail(
        accidentHistoryRowJson(
          latitude: null,
          longitude: null,
          locationAddress: 'Jalna Road, Aurangabad',
        ),
      ),
    );

    expect(find.byType(AccidentLocationMap), findsNothing);
    // The address alone is still worth showing.
    expect(find.text('Jalna Road, Aurangabad'), findsOneWidget);
    expect(
      find.text('The server recorded no coordinates for this accident.'),
      findsOneWidget,
    );
  });

  testWidgets('nothing fabricated when the server recorded no time', (
    WidgetTester tester,
  ) async {
    await pumpDetail(
      tester,
      buildDetail(accidentHistoryRowJson(detectedAt: null)),
    );

    expect(find.text('Time not recorded'), findsOneWidget);
    expect(find.text('The server recorded no time.'), findsOneWidget);
  });

  testWidgets('nothing fabricated when severity and magnitude are absent', (
    WidgetTester tester,
  ) async {
    await pumpDetail(
      tester,
      buildDetail(
        accidentHistoryRowJson(severity: null, impactMagnitude: null),
      ),
    );

    expect(find.byType(SeverityBadge), findsNothing);
    expect(find.text('0.00 G'), findsNothing);
    expect(
      find.text('The server recorded no severity or magnitude.'),
      findsOneWidget,
    );
  });

  testWidgets('an unreadable status is said to be unreadable, not guessed', (
    WidgetTester tester,
  ) async {
    await pumpDetail(
      tester,
      buildDetail(accidentHistoryRowJson(status: 'TELEPORTED')),
    );

    expect(find.byType(AccidentStatusChip), findsNothing);
    expect(
      find.text('The server reported a status this app does not recognise.'),
      findsOneWidget,
    );
  });

  testWidgets('the outcome section states what the backend actually did', (
    WidgetTester tester,
  ) async {
    await pumpDetail(
      tester,
      buildDetail(
        accidentHistoryRowJson(
          status: 'ALERT_SENT',
          alertSent: true,
          driverResponded: false,
          confirmationAttempts: 2,
          maxConfirmationAttempts: 3,
        ),
      ),
    );

    // Labels. `InfoRow` renders them in upper case.
    expect(find.text('STATUS'), findsOneWidget);
    expect(find.text('EMERGENCY ALERT DISPATCHED'), findsOneWidget);
    expect(find.text('DRIVER RESPONDED'), findsOneWidget);
    expect(find.text('CONFIRMATION PROMPTS'), findsOneWidget);

    // Values.
    expect(find.text('Emergency alert sent'), findsWidgets);
    expect(find.text('2 of 3'), findsOneWidget);
  });

  testWidgets('a suspected false positive is shown with the server reason', (
    WidgetTester tester,
  ) async {
    await pumpDetail(
      tester,
      buildDetail(
        accidentHistoryRowJson(
          falsePositiveSuspected: true,
          falsePositiveReason: 'Free fall was detected before the impact.',
        ),
      ),
    );

    expect(find.text('POSSIBLE FALSE POSITIVE'), findsOneWidget);
    expect(
      find.text('Free fall was detected before the impact.'),
      findsOneWidget,
    );
  });
}
