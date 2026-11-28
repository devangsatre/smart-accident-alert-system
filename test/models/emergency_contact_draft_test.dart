import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/emergency_contact_draft.dart';

import '../helpers/auth_test_data.dart';

void main() {
  group('toJson', () {
    test('always carries the signed-in driver id and the required fields', () {
      final Map<String, dynamic> body = const EmergencyContactDraft(
        contactName: 'Priya Sharma',
        contactPhone: '9123456789',
      ).toJson(testDriverId);

      expect(body, <String, dynamic>{
        'driverId': testDriverId,
        'contactName': 'Priya Sharma',
        'contactPhone': '9123456789',
        'priority': 1,
      });
    });

    test('omits the optional fields when they are blank', () {
      // Blank means "not supplied", not "supply an empty string" - the backend
      // stores null and the alerting path skips a contact with no email.
      final Map<String, dynamic> body = const EmergencyContactDraft(
        contactName: 'Priya Sharma',
        contactPhone: '9123456789',
        contactEmail: '   ',
        relationship: '',
      ).toJson(testDriverId);

      expect(body.containsKey('contactEmail'), isFalse);
      expect(body.containsKey('relationship'), isFalse);
    });

    test('trims the fields it does send', () {
      final Map<String, dynamic> body = const EmergencyContactDraft(
        contactName: '  Priya Sharma  ',
        contactPhone: ' 9123456789 ',
        contactEmail: ' priya@gmail.com ',
        relationship: ' wife ',
      ).toJson(testDriverId);

      expect(body['contactName'], 'Priya Sharma');
      expect(body['contactPhone'], '9123456789');
      expect(body['contactEmail'], 'priya@gmail.com');
      expect(body['relationship'], 'wife');
    });

    test('carries a chosen priority', () {
      final Map<String, dynamic> body = const EmergencyContactDraft(
        contactName: 'Priya Sharma',
        contactPhone: '9123456789',
        priority: 4,
      ).toJson(testDriverId);

      expect(body['priority'], 4);
    });

    test('a nullable optional field is omitted just like a blank one', () {
      final Map<String, dynamic> body = const EmergencyContactDraft(
        contactName: 'Priya Sharma',
        contactPhone: '9123456789',
        contactEmail: null,
        relationship: null,
      ).toJson(testDriverId);

      expect(body.containsKey('contactEmail'), isFalse);
      expect(body.containsKey('relationship'), isFalse);
    });
  });
}
