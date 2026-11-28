import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/emergency_contact.dart';
import 'package:accident_alert_app/widgets/emergency_contact_card.dart';

import '../helpers/auth_test_data.dart';

/// Wraps the card in the minimum a widget test needs.
Future<void> pumpCard(
  WidgetTester tester, {
  required EmergencyContact contact,
  bool isRemoving = false,
  VoidCallback? onRemove,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: EmergencyContactCard(
          contact: contact,
          isRemoving: isRemoving,
          onRemove: onRemove ?? () {},
        ),
      ),
    ),
  );
}

EmergencyContact contact({
  String name = 'Priya Sharma',
  String? email = 'priya@gmail.com',
  String? relationship = 'wife',
  int priority = 1,
}) {
  return EmergencyContact(
    id: 3,
    driverId: testDriverId,
    contactName: name,
    contactPhone: '9123456789',
    contactEmail: email,
    relationship: relationship,
    priority: priority,
    isActive: true,
  );
}

void main() {
  testWidgets('shows the name, grouped phone and priority', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, contact: contact());

    expect(find.text('Priya Sharma'), findsOneWidget);
    expect(find.text('91234 56789'), findsOneWidget);
    expect(find.text('Priority 1'), findsOneWidget);
  });

  testWidgets('shows the email and relationship when the backend has them', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, contact: contact());

    expect(find.text('priya@gmail.com'), findsOneWidget);
    expect(find.text('wife'), findsOneWidget);
  });

  testWidgets('leaves out the optional chips and line when they are absent', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, contact: contact(email: null, relationship: null));

    expect(find.text('Priya Sharma'), findsOneWidget);
    // No relationship chip and no email line.
    expect(find.text('wife'), findsNothing);
    expect(find.byType(Chip), findsOneWidget);
  });

  testWidgets('builds a two-letter monogram from the name', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, contact: contact(name: 'Priya Sharma'));

    expect(find.text('PS'), findsOneWidget);
  });

  testWidgets('a single-word name yields one initial', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, contact: contact(name: 'Priya'));

    expect(find.text('P'), findsOneWidget);
  });

  testWidgets('tapping the delete control calls onRemove', (
    WidgetTester tester,
  ) async {
    int taps = 0;
    await pumpCard(tester, contact: contact(), onRemove: () => taps++);

    await tester.tap(find.byIcon(Icons.delete_outline));

    expect(taps, 1);
  });

  testWidgets('while removing, the button is replaced by a spinner', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, contact: contact(), isRemoving: true);

    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
