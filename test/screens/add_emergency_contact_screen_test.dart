import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/models/emergency_contact.dart';
import 'package:accident_alert_app/screens/add_emergency_contact_screen.dart';
import 'package:accident_alert_app/services/api_endpoints.dart';

import '../helpers/auth_test_data.dart';

/// Hosts the add form the way the contacts screen does, so the
/// pop-with-a-contact contract can be observed.
class _AddContactHost extends StatefulWidget {
  const _AddContactHost({required this.services});

  final AppServices services;

  @override
  State<_AddContactHost> createState() => _AddContactHostState();
}

class _AddContactHostState extends State<_AddContactHost> {
  EmergencyContact? created;

  Future<void> _open() async {
    final EmergencyContact? result = await Navigator.of(context)
        .push<EmergencyContact>(
          MaterialPageRoute<EmergencyContact>(
            builder: (_) => AddEmergencyContactScreen(
              services: widget.services,
              driverId: testDriverId,
            ),
          ),
        );

    if (!mounted) {
      return;
    }
    setState(() => created = result);
  }

  @override
  Widget build(BuildContext context) {
    if (created != null) {
      return Scaffold(body: Text('popped with ${created!.contactName}'));
    }

    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: _open,
          child: const Text('Open add contact'),
        ),
      ),
    );
  }
}

/// The widget under test plus everything it was wired to.
class AddContactHarness {
  AddContactHarness({
    required this.widget,
    required this.services,
    required this.requests,
  });

  final Widget widget;
  final AppServices services;
  final List<http.Request> requests;
}

Future<AddContactHarness> buildHarness(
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

  return AddContactHarness(
    widget: MaterialApp(home: _AddContactHost(services: services)),
    services: services,
    requests: requests,
  );
}

Future<void> openForm(WidgetTester tester) async {
  await tester.tap(find.text('Open add contact'));
  await tester.pumpAndSettle();
}

/// Field order in `AddEmergencyContactScreen.build`.
const int _name = 0;
const int _phone = 1;
const int _email = 2;
const int _relationship = 3;

Future<void> fillForm(
  WidgetTester tester, {
  String name = 'Priya Sharma',
  String phone = '9123456789',
  String email = '',
  String relationship = '',
}) async {
  await tester.enterText(find.byType(TextFormField).at(_name), name);
  await tester.enterText(find.byType(TextFormField).at(_phone), phone);
  await tester.enterText(find.byType(TextFormField).at(_email), email);
  await tester.enterText(
    find.byType(TextFormField).at(_relationship),
    relationship,
  );
}

/// The submit button, told apart from any other `Add contact` text.
Finder submitButton() => find.widgetWithText(FilledButton, 'Add contact');

Future<void> submit(WidgetTester tester) async {
  await tester.ensureVisible(submitButton());
  await tester.pumpAndSettle();
  await tester.tap(submitButton());
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  testWidgets('shows a field for every EmergencyContactRequest property', (
    WidgetTester tester,
  ) async {
    final AddContactHarness harness = await buildHarness(
      (_) async => http.Response(emergencyContactAddedBody(), 201),
    );

    await tester.pumpWidget(harness.widget);
    await openForm(tester);

    expect(find.text('Contact name'), findsOneWidget);
    expect(find.text('Phone number'), findsOneWidget);
    expect(find.text('Email (optional)'), findsOneWidget);
    expect(find.text('Relationship (optional)'), findsOneWidget);
    expect(find.text('Priority'), findsOneWidget);
    expect(find.text('Add contact'), findsWidgets);
  });

  testWidgets('priority 1 is spelled out as the first to be notified', (
    WidgetTester tester,
  ) async {
    final AddContactHarness harness = await buildHarness(
      (_) async => http.Response(emergencyContactAddedBody(), 201),
    );

    await tester.pumpWidget(harness.widget);
    await openForm(tester);

    expect(find.text('1 - first to be notified'), findsOneWidget);
  });

  testWidgets('an empty form never reaches the backend', (
    WidgetTester tester,
  ) async {
    final AddContactHarness harness = await buildHarness(
      (_) async => http.Response(emergencyContactAddedBody(), 201),
    );

    await tester.pumpWidget(harness.widget);
    await openForm(tester);
    await submit(tester);

    expect(find.text("Enter the contact's name."), findsOneWidget);
    expect(find.text("Enter the contact's phone number."), findsOneWidget);
    expect(harness.requests, isEmpty);
  });

  testWidgets('a phone number that is not 10 digits is rejected locally', (
    WidgetTester tester,
  ) async {
    final AddContactHarness harness = await buildHarness(
      (_) async => http.Response(emergencyContactAddedBody(), 201),
    );

    await tester.pumpWidget(harness.widget);
    await openForm(tester);
    await fillForm(tester, phone: '123');
    await submit(tester);

    expect(
      find.text('Enter exactly 10 digits, for example 9876543210.'),
      findsOneWidget,
    );
    expect(harness.requests, isEmpty);
  });

  testWidgets('a malformed optional email is rejected locally', (
    WidgetTester tester,
  ) async {
    final AddContactHarness harness = await buildHarness(
      (_) async => http.Response(emergencyContactAddedBody(), 201),
    );

    await tester.pumpWidget(harness.widget);
    await openForm(tester);
    await fillForm(tester, email: 'not-an-email');
    await submit(tester);

    expect(
      find.text('That does not look like an email address.'),
      findsOneWidget,
    );
    expect(harness.requests, isEmpty);
  });

  testWidgets('a successful add pops with the created contact', (
    WidgetTester tester,
  ) async {
    final AddContactHarness harness = await buildHarness(
      (_) async => http.Response(emergencyContactAddedBody(), 201),
    );

    await tester.pumpWidget(harness.widget);
    await openForm(tester);
    await fillForm(tester);
    await submit(tester);

    expect(harness.requests, hasLength(1));
    expect(harness.requests.single.url.path, ApiEndpoints.emergencyContactAdd);

    expect(find.text('popped with Priya Sharma'), findsOneWidget);
  });

  testWidgets('the body carries the signed-in driver and the typed values', (
    WidgetTester tester,
  ) async {
    final AddContactHarness harness = await buildHarness(
      (_) async => http.Response(emergencyContactAddedBody(), 201),
    );

    await tester.pumpWidget(harness.widget);
    await openForm(tester);
    await fillForm(tester, relationship: 'wife', email: 'priya@gmail.com');
    await submit(tester);

    final Map<String, dynamic> body =
        jsonDecode(harness.requests.single.body) as Map<String, dynamic>;

    expect(body['driverId'], testDriverId);
    expect(body['contactName'], 'Priya Sharma');
    expect(body['contactPhone'], '9123456789');
    expect(body['contactEmail'], 'priya@gmail.com');
    expect(body['relationship'], 'wife');
    expect(body['priority'], 1);
  });

  testWidgets('a chosen priority is sent instead of the default', (
    WidgetTester tester,
  ) async {
    final AddContactHarness harness = await buildHarness(
      (_) async => http.Response(emergencyContactAddedBody(), 201),
    );

    await tester.pumpWidget(harness.widget);
    await openForm(tester);
    await fillForm(tester);

    await tester.ensureVisible(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3').last);
    await tester.pumpAndSettle();

    await submit(tester);

    final Map<String, dynamic> body =
        jsonDecode(harness.requests.single.body) as Map<String, dynamic>;

    expect(body['priority'], 3);
  });

  testWidgets('a per-field rejection is shown on the field itself', (
    WidgetTester tester,
  ) async {
    final AddContactHarness harness = await buildHarness(
      (_) async => http.Response(
        errorBody(
          'Validation failed: {contactPhone=Contact phone must be exactly '
          '10 digits}',
        ),
        400,
      ),
    );

    await tester.pumpWidget(harness.widget);
    await openForm(tester);
    await fillForm(tester);
    await submit(tester);

    expect(
      find.text('Contact phone must be exactly 10 digits'),
      findsOneWidget,
    );
    expect(find.byType(AddEmergencyContactScreen), findsOneWidget);
  });

  testWidgets('a rejection with no field names shows the banner instead', (
    WidgetTester tester,
  ) async {
    final AddContactHarness harness = await buildHarness(
      (_) async => http.Response(
        errorBody('Internal server error: the contact could not be saved'),
        500,
      ),
    );

    await tester.pumpWidget(harness.widget);
    await openForm(tester);
    await fillForm(tester);
    await submit(tester);

    expect(find.text('the contact could not be saved'), findsOneWidget);
    expect(find.byType(AddEmergencyContactScreen), findsOneWidget);
  });

  testWidgets('the button is disabled while the request is in flight', (
    WidgetTester tester,
  ) async {
    final AddContactHarness harness = await buildHarness(
      (_) async => http.Response(emergencyContactAddedBody(), 201),
    );

    await tester.pumpWidget(harness.widget);
    await openForm(tester);
    await fillForm(tester);

    await tester.ensureVisible(submitButton());
    await tester.pumpAndSettle();
    await tester.tap(submitButton());
    await tester.pump();

    // One frame in, the request is still outstanding. The label has been
    // replaced by a spinner, so the button is found by type - it is the only
    // FilledButton on this screen.
    final FilledButton button = tester.widget<FilledButton>(
      find.byType(FilledButton),
    );
    expect(button.onPressed, isNull, reason: 'a second tap must be impossible');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpAndSettle();
  });
}
