import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/screens/add_emergency_contact_screen.dart';
import 'package:accident_alert_app/screens/emergency_contacts_screen.dart';
import 'package:accident_alert_app/services/api_endpoints.dart';
import 'package:accident_alert_app/widgets/emergency_contact_card.dart';

import '../helpers/auth_test_data.dart';

/// The widget under test plus everything it was wired to.
class ContactsHarness {
  ContactsHarness({
    required this.widget,
    required this.services,
    required this.requests,
  });

  final Widget widget;
  final AppServices services;
  final List<http.Request> requests;
}

/// Builds the screen already signed in.
///
/// The contacts endpoints require a token, and [ApiClient] refuses to send an
/// authenticated request without a session - so a harness that skipped the
/// sign-in would never reach the fake backend at all.
Future<ContactsHarness> buildHarness(
  Future<http.Response> Function(http.Request request) respond,
) async {
  final List<http.Request> requests = <http.Request>[];

  final AppServices services = AppServices(
    httpClient: MockClient((http.Request request) {
      requests.add(request);
      return respond(request);
    }),
  );

  await services.sessionStore.save(sampleSession());

  return ContactsHarness(
    widget: MaterialApp(
      home: EmergencyContactsScreen(services: services, driverId: testDriverId),
    ),
    services: services,
    requests: requests,
  );
}

/// Pumps past the contacts request.
///
/// Not `pumpAndSettle`: while the request is in flight the screen shows a
/// `CircularProgressIndicator`, which never settles.
Future<void> settleLoad(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 100));
}

/// A list response with the two contacts most of these tests use.
String twoContactsBody() {
  return emergencyContactListBody(
    contacts: <Map<String, dynamic>>[
      emergencyContactJson(id: 3, contactName: 'Priya Sharma', priority: 1),
      emergencyContactJson(
        id: 4,
        contactName: 'Anil Sharma',
        contactPhone: '9876543210',
        priority: 2,
      ),
    ],
  );
}

/// The submit button on the add screen, told apart from the FAB underneath it
/// which carries the same label.
Finder addSubmitButton() => find.widgetWithText(FilledButton, 'Add contact');

/// Fills the two fields the add form requires and submits.
Future<void> fillAndSubmitAddForm(
  WidgetTester tester, {
  String name = 'Meera Sharma',
  String phone = '9000000000',
}) async {
  await tester.enterText(find.byType(TextFormField).at(0), name);
  await tester.enterText(find.byType(TextFormField).at(1), phone);
  await tester.ensureVisible(addSubmitButton());
  await tester.pumpAndSettle();
  await tester.tap(addSubmitButton());
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  testWidgets('shows a spinner while the contacts are loading', (
    WidgetTester tester,
  ) async {
    final ContactsHarness harness = await buildHarness(
      (_) async => http.Response(twoContactsBody(), 200),
    );

    await tester.pumpWidget(harness.widget);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await settleLoad(tester);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('renders one card per contact the backend returned', (
    WidgetTester tester,
  ) async {
    final ContactsHarness harness = await buildHarness(
      (_) async => http.Response(twoContactsBody(), 200),
    );

    await tester.pumpWidget(harness.widget);
    await settleLoad(tester);

    expect(find.byType(EmergencyContactCard), findsNWidgets(2));
    expect(find.text('Priya Sharma'), findsOneWidget);
    expect(find.text('Anil Sharma'), findsOneWidget);
    expect(find.text('Priority 1'), findsOneWidget);
    expect(find.text('Priority 2'), findsOneWidget);
  });

  testWidgets('shows the phone number grouped for reading', (
    WidgetTester tester,
  ) async {
    final ContactsHarness harness = await buildHarness(
      (_) async => http.Response(twoContactsBody(), 200),
    );

    await tester.pumpWidget(harness.widget);
    await settleLoad(tester);

    expect(find.text('91234 56789'), findsOneWidget);
  });

  testWidgets('asks the signed-in driver for their own contacts', (
    WidgetTester tester,
  ) async {
    final ContactsHarness harness = await buildHarness(
      (_) async => http.Response(twoContactsBody(), 200),
    );

    await tester.pumpWidget(harness.widget);
    await settleLoad(tester);

    expect(harness.requests, hasLength(1));
    expect(
      harness.requests.single.url.path,
      ApiEndpoints.emergencyContactsForDriver(testDriverId),
    );
  });

  testWidgets('an empty address book invites the driver to add one', (
    WidgetTester tester,
  ) async {
    final ContactsHarness harness = await buildHarness(
      (_) async => http.Response(emergencyContactListBody(), 200),
    );

    await tester.pumpWidget(harness.widget);
    await settleLoad(tester);

    expect(find.text('No emergency contacts yet'), findsOneWidget);
    expect(find.text('Add your first contact'), findsOneWidget);
    expect(find.byType(EmergencyContactCard), findsNothing);
  });

  testWidgets('a failed load explains itself and offers a retry', (
    WidgetTester tester,
  ) async {
    int attempts = 0;

    final ContactsHarness harness = await buildHarness((_) async {
      attempts++;
      if (attempts == 1) {
        return http.Response(
          errorBody('Internal server error: could not read contacts'),
          500,
        );
      }
      return http.Response(twoContactsBody(), 200);
    });

    await tester.pumpWidget(harness.widget);
    await settleLoad(tester);

    expect(find.text('Could not load your contacts'), findsOneWidget);
    expect(find.text('could not read contacts'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    // Retrying now succeeds.
    await tester.tap(find.text('Retry'));
    await settleLoad(tester);

    expect(attempts, 2);
    expect(find.byType(EmergencyContactCard), findsNWidgets(2));
  });

  testWidgets('an unreachable backend is explained rather than crashing', (
    WidgetTester tester,
  ) async {
    final ContactsHarness harness = await buildHarness(
      (_) async => throw http.ClientException('connection refused'),
    );

    await tester.pumpWidget(harness.widget);
    await settleLoad(tester);

    expect(find.text('Could not load your contacts'), findsOneWidget);
    expect(find.textContaining('Could not reach the server'), findsOneWidget);
  });

  testWidgets('adding a contact folds the created row into the list', (
    WidgetTester tester,
  ) async {
    final ContactsHarness harness = await buildHarness((http.Request request) {
      if (request.method == 'POST') {
        return Future<http.Response>.value(
          http.Response(
            emergencyContactAddedBody(
              contact: emergencyContactJson(
                id: 5,
                contactName: 'Meera Sharma',
                contactPhone: '9000000000',
                priority: 1,
              ),
            ),
            201,
          ),
        );
      }
      return Future<http.Response>.value(http.Response(twoContactsBody(), 200));
    });

    await tester.pumpWidget(harness.widget);
    await settleLoad(tester);

    await tester.tap(find.text('Add contact'));
    await tester.pumpAndSettle();

    expect(find.byType(AddEmergencyContactScreen), findsOneWidget);

    await fillAndSubmitAddForm(tester);

    // Back on the list, which now has three cards and says what happened.
    expect(find.byType(AddEmergencyContactScreen), findsNothing);
    expect(find.byType(EmergencyContactCard), findsNWidgets(3));
    expect(find.text('Meera Sharma'), findsOneWidget);
    expect(find.text('Meera Sharma added.'), findsOneWidget);
  });

  testWidgets('the created contact is placed by priority, not appended', (
    WidgetTester tester,
  ) async {
    final ContactsHarness harness = await buildHarness((http.Request request) {
      if (request.method == 'POST') {
        return Future<http.Response>.value(
          http.Response(
            emergencyContactAddedBody(
              contact: emergencyContactJson(
                id: 5,
                contactName: 'Meera Sharma',
                // Priority 1, so it must sort ahead of Anil (priority 2).
                priority: 1,
              ),
            ),
            201,
          ),
        );
      }
      return Future<http.Response>.value(
        http.Response(
          emergencyContactListBody(
            contacts: <Map<String, dynamic>>[
              emergencyContactJson(
                id: 4,
                contactName: 'Anil Sharma',
                priority: 2,
              ),
            ],
          ),
          200,
        ),
      );
    });

    await tester.pumpWidget(harness.widget);
    await settleLoad(tester);

    await tester.tap(find.text('Add contact'));
    await tester.pumpAndSettle();

    await fillAndSubmitAddForm(tester);

    final List<EmergencyContactCard> cards = tester
        .widgetList<EmergencyContactCard>(find.byType(EmergencyContactCard))
        .toList();

    expect(cards.first.contact.contactName, 'Meera Sharma');
    expect(cards.last.contact.contactName, 'Anil Sharma');
  });

  testWidgets('removing a contact asks first, then deletes it', (
    WidgetTester tester,
  ) async {
    final ContactsHarness harness = await buildHarness((http.Request request) {
      if (request.method == 'DELETE') {
        return Future<http.Response>.value(
          http.Response(emergencyContactDeletedBody(), 200),
        );
      }
      return Future<http.Response>.value(http.Response(twoContactsBody(), 200));
    });

    await tester.pumpWidget(harness.widget);
    await settleLoad(tester);

    // The delete control on the first card.
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();

    expect(find.text('Remove contact?'), findsOneWidget);

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    final http.Request delete = harness.requests.last;
    expect(delete.method, 'DELETE');
    expect(delete.url.path, ApiEndpoints.emergencyContact(3));

    expect(find.byType(EmergencyContactCard), findsOneWidget);
    expect(find.text('Priya Sharma'), findsNothing);
    expect(find.text('Priya Sharma removed.'), findsOneWidget);
  });

  testWidgets('cancelling the confirmation deletes nothing', (
    WidgetTester tester,
  ) async {
    final ContactsHarness harness = await buildHarness(
      (_) async => http.Response(twoContactsBody(), 200),
    );

    await tester.pumpWidget(harness.widget);
    await settleLoad(tester);

    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Remove contact?'), findsNothing);
    expect(find.byType(EmergencyContactCard), findsNWidgets(2));
    expect(
      harness.requests.where((http.Request r) => r.method == 'DELETE'),
      isEmpty,
    );
  });

  testWidgets('a failed delete keeps the contact and explains why', (
    WidgetTester tester,
  ) async {
    final ContactsHarness harness = await buildHarness((http.Request request) {
      if (request.method == 'DELETE') {
        return Future<http.Response>.value(
          http.Response(errorBody('Contact not found: 3'), 404),
        );
      }
      return Future<http.Response>.value(http.Response(twoContactsBody(), 200));
    });

    await tester.pumpWidget(harness.widget);
    await settleLoad(tester);

    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    // The row is still there, with the backend's reason on a snackbar.
    expect(find.byType(EmergencyContactCard), findsNWidgets(2));
    expect(find.text('Contact not found: 3'), findsOneWidget);
  });
}
