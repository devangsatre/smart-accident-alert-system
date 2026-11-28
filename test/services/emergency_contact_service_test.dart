import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/models/api_exception.dart';
import 'package:accident_alert_app/models/emergency_contact.dart';
import 'package:accident_alert_app/models/emergency_contact_draft.dart';
import 'package:accident_alert_app/services/api_client.dart';
import 'package:accident_alert_app/services/api_endpoints.dart';
import 'package:accident_alert_app/services/emergency_contact_service.dart';
import 'package:accident_alert_app/storage/session_store.dart';

import '../helpers/auth_test_data.dart';

/// The service under test, plus everything it was wired to.
class Harness {
  Harness({
    required this.service,
    required this.requests,
    required this.sessionStore,
  });

  final EmergencyContactService service;
  final List<http.Request> requests;
  final SessionStore sessionStore;
}

/// Builds a service backed by a fake HTTP layer, already signed in.
///
/// The contacts endpoints all require a token, so the session has to exist
/// before the first request or the client refuses to send one.
Future<Harness> buildHarness(
  Future<http.Response> Function(http.Request request) respond,
) async {
  final SessionStore sessionStore = SessionStore();
  await sessionStore.save(sampleSession());

  final List<http.Request> requests = <http.Request>[];

  final EmergencyContactService service = EmergencyContactService(
    apiClient: ApiClient(
      sessionStore: sessionStore,
      baseUrl: 'http://10.0.2.2:8081',
      httpClient: MockClient((http.Request request) {
        requests.add(request);
        return respond(request);
      }),
    ),
  );

  return Harness(
    service: service,
    requests: requests,
    sessionStore: sessionStore,
  );
}

/// A draft with the same shape the add form produces.
EmergencyContactDraft draft({
  String name = 'Priya Sharma',
  String phone = '9123456789',
  String? email = 'priya@gmail.com',
  String? relationship = 'wife',
  int priority = 1,
}) {
  return EmergencyContactDraft(
    contactName: name,
    contactPhone: phone,
    contactEmail: email,
    relationship: relationship,
    priority: priority,
  );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('contactsFor', () {
    test('asks for the signed-in driver\'s contacts', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(emergencyContactListBody(), 200),
      );

      await harness.service.contactsFor(testDriverId);

      final http.Request request = harness.requests.single;
      expect(request.method, 'GET');
      expect(
        request.url.path,
        ApiEndpoints.emergencyContactsForDriver(testDriverId),
      );
      expect(request.headers['Authorization'], startsWith('Bearer '));
    });

    test('parses the contacts the backend returned, in its order', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          emergencyContactListBody(
            contacts: <Map<String, dynamic>>[
              emergencyContactJson(id: 3, contactName: 'Priya Sharma'),
              emergencyContactJson(
                id: 4,
                contactName: 'Anil Sharma',
                contactPhone: '9876543210',
                priority: 2,
              ),
            ],
          ),
          200,
        ),
      );

      final List<EmergencyContact> contacts = await harness.service.contactsFor(
        testDriverId,
      );

      expect(contacts, hasLength(2));
      expect(contacts.first.id, 3);
      expect(contacts.first.contactName, 'Priya Sharma');
      expect(contacts.last.priority, 2);
    });

    test('an empty address book is an empty list, not a failure', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(emergencyContactListBody(), 200),
      );

      expect(await harness.service.contactsFor(testDriverId), isEmpty);
    });

    test('drops a malformed row instead of failing the whole list', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          emergencyContactListBody(
            contacts: <Map<String, dynamic>>[
              // No id or phone - `EmergencyContact.fromJson` cannot accept it.
              <String, dynamic>{'contactName': 'Nameless'},
              emergencyContactJson(id: 9, contactName: 'Priya Sharma'),
            ],
          ),
          200,
        ),
      );

      final List<EmergencyContact> contacts = await harness.service.contactsFor(
        testDriverId,
      );

      expect(contacts, hasLength(1));
      expect(contacts.single.id, 9);
    });

    test('a 2xx with no list is reported as an unreadable response', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          jsonEncode(<String, dynamic>{
            'success': true,
            'message': 'Found 0 contact(s)',
            'data': null,
          }),
          200,
        ),
      );

      await expectLater(
        harness.service.contactsFor(testDriverId),
        throwsA(
          isA<ApiException>().having(
            (ApiException error) => error.kind,
            'kind',
            ApiFailureKind.server,
          ),
        ),
      );
    });

    test('a rejected token surfaces as unauthorized', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(errorBody('Unauthorized'), 403),
      );

      await expectLater(
        harness.service.contactsFor(testDriverId),
        throwsA(
          isA<ApiException>()
              .having(
                (ApiException error) => error.kind,
                'kind',
                ApiFailureKind.unauthorized,
              )
              .having(
                (ApiException error) => error.requiresSignIn,
                'requiresSignIn',
                isTrue,
              ),
        ),
      );
    });

    test('an unreachable backend is reported as a network failure', () async {
      final Harness harness = await buildHarness(
        (_) async => throw http.ClientException('connection refused'),
      );

      await expectLater(
        harness.service.contactsFor(testDriverId),
        throwsA(
          isA<ApiException>().having(
            (ApiException error) => error.kind,
            'kind',
            ApiFailureKind.network,
          ),
        ),
      );
    });
  });

  group('add', () {
    test(
      'posts the draft to the add endpoint and returns the stored row',
      () async {
        final Harness harness = await buildHarness(
          (_) async => http.Response(emergencyContactAddedBody(), 201),
        );

        final EmergencyContact created = await harness.service.add(
          testDriverId,
          draft(),
        );

        final http.Request request = harness.requests.single;
        expect(request.method, 'POST');
        expect(request.url.path, ApiEndpoints.emergencyContactAdd);
        expect(created.id, emergencyContactJson()['id']);
        expect(created.contactName, 'Priya Sharma');
      },
    );

    test('the required fields are sent exactly as EmergencyContactRequest declares', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(emergencyContactAddedBody(), 201),
      );

      await harness.service.add(
        testDriverId,
        draft(priority: 2, email: null, relationship: null),
      );

      final Map<String, dynamic> body =
          jsonDecode(harness.requests.single.body) as Map<String, dynamic>;

      expect(body, <String, dynamic>{
        'driverId': testDriverId,
        'contactName': 'Priya Sharma',
        'contactPhone': '9123456789',
        'priority': 2,
      });
      // Blank optionals are omitted rather than sent as empty strings, so the
      // backend stores null.
      expect(body.containsKey('contactEmail'), isFalse);
      expect(body.containsKey('relationship'), isFalse);
    });

    test(
      'the optional fields are sent when the driver fills them in',
      () async {
        final Harness harness = await buildHarness(
          (_) async => http.Response(emergencyContactAddedBody(), 201),
        );

        await harness.service.add(testDriverId, draft());

        final Map<String, dynamic> body =
            jsonDecode(harness.requests.single.body) as Map<String, dynamic>;

        expect(body['contactEmail'], 'priya@gmail.com');
        expect(body['relationship'], 'wife');
      },
    );

    test('a per-field rejection keeps the backend field names', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          errorBody(
            'Validation failed: {contactPhone=Contact phone must be exactly '
            '10 digits}',
          ),
          400,
        ),
      );

      await expectLater(
        harness.service.add(testDriverId, draft(phone: '123')),
        throwsA(
          isA<ApiException>()
              .having(
                (ApiException error) => error.kind,
                'kind',
                ApiFailureKind.validation,
              )
              .having(
                (ApiException error) => error.fieldErrors,
                'fieldErrors',
                <String, String>{
                  'contactPhone': 'Contact phone must be exactly 10 digits',
                },
              ),
        ),
      );
    });

    test('a 201 without the created contact is rejected', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          jsonEncode(<String, dynamic>{
            'success': true,
            'message': 'Emergency contact added successfully',
            'data': null,
          }),
          201,
        ),
      );

      await expectLater(
        harness.service.add(testDriverId, draft()),
        throwsA(isA<ApiException>()),
      );
    });

    test('a 201 whose data is not a usable contact is rejected', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(
          jsonEncode(<String, dynamic>{
            'success': true,
            'message': 'Emergency contact added successfully',
            // No id, so it cannot be deleted later - not a usable row.
            'data': <String, dynamic>{'contactName': 'Priya Sharma'},
          }),
          201,
        ),
      );

      await expectLater(
        harness.service.add(testDriverId, draft()),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('remove', () {
    test('deletes the contact by id and expects no payload', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(emergencyContactDeletedBody(), 200),
      );

      await harness.service.remove(42);

      final http.Request request = harness.requests.single;
      expect(request.method, 'DELETE');
      expect(request.url.path, ApiEndpoints.emergencyContact(42));
      expect(request.headers['Authorization'], startsWith('Bearer '));
    });

    test('a missing contact surfaces as notFound', () async {
      final Harness harness = await buildHarness(
        (_) async => http.Response(errorBody('Contact not found: 42'), 404),
      );

      await expectLater(
        harness.service.remove(42),
        throwsA(
          isA<ApiException>().having(
            (ApiException error) => error.kind,
            'kind',
            ApiFailureKind.notFound,
          ),
        ),
      );
    });
  });
}
