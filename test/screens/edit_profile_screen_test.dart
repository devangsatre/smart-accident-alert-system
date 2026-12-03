import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/screens/edit_profile_screen.dart';
import 'package:accident_alert_app/screens/profile_screen.dart';
import 'package:accident_alert_app/services/api_endpoints.dart';

import '../helpers/auth_test_data.dart';
import '../helpers/profile_test_data.dart';

/// The fake backend behind the profile and edit screens.
///
/// Only the socket is faked. The screens, the `DriverProfileService` and the
/// `DriverProfileController` are the real ones, so a passing test here says the
/// whole read-then-write-then-refresh path works - not that a stub was called.
class ProfileBackend {
  /// Replies to hand back in order: a `String` (200), a `Map` with `status` and
  /// `body`, or a `ClientException` to throw.
  final List<Object> _replies = <Object>[];

  /// Every request that reached the fake socket, in order.
  final List<http.Request> requests = <http.Request>[];

  /// When set, the *next* request waits for this before answering.
  ///
  /// Used to hold a save open so the form's in-flight state can be observed.
  Completer<void>? gate;

  void queueBody(String body) => _replies.add(body);

  void queueResponse(int statusCode, String body) =>
      _replies.add(<String, Object>{'status': statusCode, 'body': body});

  /// Queues a request that never reaches a server at all.
  void queueTransportFailure() =>
      _replies.add(http.ClientException('connection refused'));

  /// Puts the profile `GET /api/driver/me` answers with at the *front* of the
  /// queue.
  ///
  /// The read always happens first - the form cannot be opened until it has -
  /// so a reply queued for a save would otherwise be spent on the read, and the
  /// save would get the fallback body instead. Inserting at the front keeps
  /// every test's own replies landing on the request it meant.
  void queueInitialRead({Map<String, dynamic>? profile}) =>
      _replies.insert(0, driverProfileBody(profile: profile));

  /// The body of the [index]th save request, decoded.
  Map<String, dynamic> bodyOfSave(int index) =>
      jsonDecode(puts[index].body) as Map<String, dynamic>;

  /// The save requests, in order - every PUT the form actually sent.
  List<http.Request> get puts => requests
      .where((http.Request request) => request.method == 'PUT')
      .toList(growable: false);

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);

    if (gate != null) {
      await gate!.future;
    }

    final Object reply = _replies.isEmpty
        ? driverProfileBody()
        : _replies.removeAt(0);

    if (reply is http.ClientException) {
      throw reply;
    }

    if (reply is Map<String, Object>) {
      return http.Response(reply['body']! as String, reply['status']! as int);
    }

    return http.Response(reply as String, 200);
  }
}

/// Pumps the profile screen and opens the edit form over it.
///
/// The form is reached the way a driver reaches it - by tapping the button on
/// the profile screen - so the two screens share one controller exactly as they
/// do in the app, and a test can assert that a save updates the cards behind
/// the form.
Future<void> openEditor(
  WidgetTester tester,
  ProfileBackend backend, {
  Map<String, dynamic>? initialProfile,
}) async {
  tester.view.physicalSize = const Size(440, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  // The read that fills the cards always runs first.
  backend.queueInitialRead(profile: initialProfile);

  final AppServices services = AppServices(
    secureStorage: const FlutterSecureStorage(),
    httpClient: MockClient(backend.handle),
    baseUrl: 'http://10.0.2.2:8081',
  );

  await services.sessionStore.save(sampleSession());

  await tester.pumpWidget(MaterialApp(home: ProfileScreen(services: services)));

  // The initial read, without `pumpAndSettle` - a spinner never settles.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));

  await tester.tap(find.text('Edit profile'));
  await tester.pumpAndSettle();
}

/// Settles a save that is not held open by [ProfileBackend.gate].
Future<void> settleSave(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pumpAndSettle();
}

/// The text currently in the form's field at [index].
///
/// Read from the `TextField` rather than the `TextEditingController` the test
/// never sees, so this asserts what is actually on screen.
String fieldText(WidgetTester tester, int index) {
  return tester
      .widget<TextField>(find.byType(TextField).at(index))
      .controller!
      .text;
}

/// Types [value] into the form's field at [index], replacing what is there.
Future<void> enterField(WidgetTester tester, int index, String value) async {
  await tester.enterText(find.byType(TextField).at(index), value);
  await tester.pump();
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('pre-fill', () {
    testWidgets('every editable field starts with the stored value', (
      WidgetTester tester,
    ) async {
      final ProfileBackend backend = ProfileBackend();

      await openEditor(tester, backend);

      expect(find.byType(EditProfileScreen), findsOneWidget);
      // 0 = name, 1 = phone, 2 = vehicle number. The blood group is a dropdown.
      expect(fieldText(tester, 0), 'Rahul Sharma');
      expect(fieldText(tester, 1), '9876543210');
      expect(fieldText(tester, 2), 'MH-12-AB-1234');
      expect(find.text('B+'), findsWidgets);
    });

    testWidgets('an unset optional field pre-fills as blank, not "null"', (
      WidgetTester tester,
    ) async {
      final ProfileBackend backend = ProfileBackend();

      await openEditor(
        tester,
        backend,
        initialProfile: driverProfileJson(
          vehicleNumber: null,
          bloodGroup: null,
        ),
      );

      expect(fieldText(tester, 2), '');
      // The dropdown's "not set" entry, rather than a bogus group.
      expect(find.text('Not set'), findsWidgets);
    });

    testWidgets('read-only fields are context, not inputs', (
      WidgetTester tester,
    ) async {
      final ProfileBackend backend = ProfileBackend();

      await openEditor(tester, backend);

      // Exactly three text inputs: name, phone, vehicle. An editable email,
      // device id or id would make a fourth.
      expect(find.byType(TextField), findsNWidgets(3));
      // The email is the JWT subject and needs its own re-authentication flow,
      // so no input on this form may carry it.
      for (int index = 0; index < 3; index++) {
        expect(fieldText(tester, index), isNot(testEmail));
      }
      // The email is still shown, so the driver knows which account they are
      // editing.
      expect(find.textContaining('Signed in as $testEmail'), findsOneWidget);
    });
  });

  group('validation', () {
    testWidgets('a blank name is refused without reaching the backend', (
      WidgetTester tester,
    ) async {
      final ProfileBackend backend = ProfileBackend();

      await openEditor(tester, backend);
      await enterField(tester, 0, '');

      await tester.tap(find.text('Save changes'));
      await settleSave(tester);

      expect(find.text('Enter your name.'), findsOneWidget);
      expect(
        backend.puts,
        isEmpty,
        reason: 'a request the backend is certain to reject is not sent',
      );
      // The form stays open rather than popping with nothing saved.
      expect(find.byType(EditProfileScreen), findsOneWidget);
    });

    testWidgets('a phone number that is not 10 digits is refused locally', (
      WidgetTester tester,
    ) async {
      final ProfileBackend backend = ProfileBackend();

      await openEditor(tester, backend);
      await enterField(tester, 1, '123');

      await tester.tap(find.text('Save changes'));
      await settleSave(tester);

      expect(
        find.text('Enter exactly 10 digits, for example 9876543210.'),
        findsOneWidget,
      );
      expect(backend.puts, isEmpty);
    });

    testWidgets('the phone field accepts digits only and stops at 10', (
      WidgetTester tester,
    ) async {
      final ProfileBackend backend = ProfileBackend();

      await openEditor(tester, backend);
      await enterField(tester, 1, '98765abc43210999');

      expect(fieldText(tester, 1), '9876543210');
    });
  });

  group('saving', () {
    testWidgets('PUTs the four editable fields to /api/driver/me', (
      WidgetTester tester,
    ) async {
      final ProfileBackend backend = ProfileBackend()
        ..queueBody(driverProfileBody(message: 'Profile updated successfully'));

      await openEditor(tester, backend);

      await enterField(tester, 0, 'Rahul S Sharma');
      await enterField(tester, 2, 'MH-12-AB-9999');

      await tester.tap(find.text('Save changes'));
      await settleSave(tester);

      final http.Request put = backend.puts.single;
      expect(put.url.path, ApiEndpoints.driverProfile);
      expect(put.headers['Authorization'], startsWith('Bearer '));

      final Map<String, dynamic> body =
          jsonDecode(put.body) as Map<String, dynamic>;

      // Exactly DriverProfileUpdateRequest's four fields. Anything else would
      // be asking the backend to change something it has no setter for.
      expect(body, <String, dynamic>{
        'name': 'Rahul S Sharma',
        'phone': '9876543210',
        'vehicleNumber': 'MH-12-AB-9999',
        'bloodGroup': 'B+',
      });
    });

    testWidgets('a successful save returns to the profile and confirms it', (
      WidgetTester tester,
    ) async {
      final ProfileBackend backend = ProfileBackend()
        ..queueBody(
          driverProfileBody(
            profile: driverProfileJson(name: 'Rahul S Sharma'),
            message: 'Profile updated successfully',
          ),
        );

      await openEditor(tester, backend);
      await enterField(tester, 0, 'Rahul S Sharma');

      await tester.tap(find.text('Save changes'));
      await settleSave(tester);

      expect(find.byType(EditProfileScreen), findsNothing);
      expect(find.text('Profile updated.'), findsOneWidget);
      // The card behind the form shows the record the server stored.
      expect(find.text('Rahul S Sharma'), findsNWidgets(2));
    });

    testWidgets('clearing an optional field sends an empty string', (
      WidgetTester tester,
    ) async {
      final ProfileBackend backend = ProfileBackend()
        ..queueBody(
          driverProfileBody(
            profile: driverProfileJson(vehicleNumber: null),
            message: 'Profile updated successfully',
          ),
        );

      await openEditor(tester, backend);
      await enterField(tester, 2, '');

      await tester.tap(find.text('Save changes'));
      await settleSave(tester);

      final Map<String, dynamic> body =
          jsonDecode(backend.puts.single.body) as Map<String, dynamic>;

      // Dropping the key would be indistinguishable from a client that never
      // knew the field existed; "" is how the app says "clear this".
      expect(body['vehicleNumber'], '');
    });

    testWidgets('the save button is disabled while the write is in flight', (
      WidgetTester tester,
    ) async {
      final ProfileBackend backend = ProfileBackend()
        ..queueBody(driverProfileBody(message: 'Profile updated successfully'));

      await openEditor(tester, backend);

      backend.gate = Completer<void>();

      await tester.tap(find.text('Save changes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // The label is replaced by a spinner, and a second tap cannot land.
      expect(find.text('Save changes'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      backend.gate!.complete();
      await settleSave(tester);

      expect(backend.puts, hasLength(1));
    });
  });

  group('a rejected save', () {
    testWidgets('a taken phone number is explained and the form stays open', (
      WidgetTester tester,
    ) async {
      final ProfileBackend backend = ProfileBackend()
        ..queueResponse(409, errorBody('Phone already registered: 9123456789'));

      await openEditor(tester, backend);
      await enterField(tester, 1, '9123456789');

      await tester.tap(find.text('Save changes'));
      await settleSave(tester);

      expect(find.text('Phone already registered: 9123456789'), findsOneWidget);
      expect(find.byType(EditProfileScreen), findsOneWidget);
      // The button is usable again, so the driver can correct the number.
      expect(find.text('Save changes'), findsOneWidget);
      // Nothing was saved, so the rejected value stays in the box for editing
      // rather than being silently thrown away.
      expect(fieldText(tester, 1), '9123456789');
    });

    testWidgets('a field rejection is shown against the field it names', (
      WidgetTester tester,
    ) async {
      final ProfileBackend backend = ProfileBackend()
        ..queueResponse(
          400,
          errorBody(
            'Validation failed: {phone=Phone must be exactly 10 digits}',
          ),
        );

      await openEditor(tester, backend);
      await enterField(tester, 1, '9123456789');

      await tester.tap(find.text('Save changes'));
      await settleSave(tester);

      // The backend's wording, against the phone field rather than in the
      // banner - the same complaint twice reads like two separate problems.
      expect(find.text('Phone must be exactly 10 digits'), findsOneWidget);
      expect(find.byType(EditProfileScreen), findsOneWidget);
    });

    testWidgets('an unreachable backend is explained rather than crashing', (
      WidgetTester tester,
    ) async {
      final ProfileBackend backend = ProfileBackend()..queueTransportFailure();

      await openEditor(tester, backend);

      await tester.tap(find.text('Save changes'));
      await settleSave(tester);

      expect(find.textContaining('Could not reach the server'), findsOneWidget);
      expect(find.byType(EditProfileScreen), findsOneWidget);
    });
  });
}
