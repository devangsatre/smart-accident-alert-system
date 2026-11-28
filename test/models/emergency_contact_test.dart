import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/emergency_contact.dart';

import '../helpers/auth_test_data.dart';

void main() {
  group('fromJson', () {
    test('parses a complete EmergencyContactResponse', () {
      final EmergencyContact? contact = EmergencyContact.fromJson(
        emergencyContactJson(),
      );

      expect(contact, isNotNull);
      expect(contact!.id, 3);
      expect(contact.driverId, testDriverId);
      expect(contact.contactName, 'Priya Sharma');
      expect(contact.contactPhone, '9123456789');
      expect(contact.contactEmail, 'priya@gmail.com');
      expect(contact.relationship, 'wife');
      expect(contact.priority, 1);
      expect(contact.isActive, isTrue);
      expect(contact.addedAt, DateTime.parse('2026-09-19T17:00:00'));
    });

    test('returns null when a field the screen needs is missing', () {
      // id, driverId, contactName and contactPhone are all required; each of
      // these is missing one of them.
      expect(EmergencyContact.fromJson(<String, dynamic>{}), isNull);
      expect(
        EmergencyContact.fromJson(<String, dynamic>{
          'id': 3,
          'driverId': testDriverId,
          'contactName': 'Priya Sharma',
        }),
        isNull,
        reason: 'no phone',
      );
      expect(
        EmergencyContact.fromJson(<String, dynamic>{
          'id': 3,
          'driverId': testDriverId,
          'contactPhone': '9123456789',
        }),
        isNull,
        reason: 'no name',
      );
    });

    test('treats a numeric string id as missing rather than crashing', () {
      expect(
        EmergencyContact.fromJson(<String, dynamic>{
          'id': '3',
          'driverId': testDriverId,
          'contactName': 'Priya Sharma',
          'contactPhone': '9123456789',
        }),
        isNull,
      );
    });

    test('accepts a JSON number for a numeric field', () {
      final EmergencyContact? contact = EmergencyContact.fromJson(
        <String, dynamic>{
          'id': 3.0,
          'driverId': testDriverId,
          'contactName': 'Priya Sharma',
          'contactPhone': '9123456789',
          'priority': 2.0,
        },
      );

      expect(contact?.id, 3);
      expect(contact?.priority, 2);
    });

    test('defaults priority to 1 when the backend omits it', () {
      final EmergencyContact? contact = EmergencyContact.fromJson(
        <String, dynamic>{
          'id': 3,
          'driverId': testDriverId,
          'contactName': 'Priya Sharma',
          'contactPhone': '9123456789',
        },
      );

      expect(contact?.priority, 1);
    });

    test('treats a contact as active unless the backend says otherwise', () {
      Map<String, dynamic> json({bool? isActive}) {
        final Map<String, dynamic> base = <String, dynamic>{
          'id': 3,
          'driverId': testDriverId,
          'contactName': 'Priya Sharma',
          'contactPhone': '9123456789',
        };
        if (isActive != null) {
          base['isActive'] = isActive;
        }
        return base;
      }

      expect(EmergencyContact.fromJson(json())?.isActive, isTrue);
      expect(
        EmergencyContact.fromJson(json(isActive: false))?.isActive,
        isFalse,
      );
    });

    test('blank optional text becomes null rather than an empty string', () {
      final EmergencyContact? contact = EmergencyContact.fromJson(
        <String, dynamic>{
          'id': 3,
          'driverId': testDriverId,
          'contactName': 'Priya Sharma',
          'contactPhone': '9123456789',
          'contactEmail': '   ',
          'relationship': '',
        },
      );

      expect(contact?.contactEmail, isNull);
      expect(contact?.relationship, isNull);
    });

    test('an unparseable addedAt is null, not a crash', () {
      final EmergencyContact? contact = EmergencyContact.fromJson(
        <String, dynamic>{
          'id': 3,
          'driverId': testDriverId,
          'contactName': 'Priya Sharma',
          'contactPhone': '9123456789',
          'addedAt': 'not a date',
        },
      );

      expect(contact, isNotNull);
      expect(contact!.addedAt, isNull);
    });
  });

  group('formattedPhone', () {
    EmergencyContact withPhone(String phone) {
      return EmergencyContact(
        id: 1,
        driverId: testDriverId,
        contactName: 'Priya Sharma',
        contactPhone: phone,
        priority: 1,
        isActive: true,
      );
    }

    test('groups the 10 digits in the middle', () {
      expect(withPhone('9123456789').formattedPhone, '91234 56789');
    });

    test('leaves anything that is not 10 digits alone', () {
      expect(withPhone('12345').formattedPhone, '12345');
      expect(withPhone('+919123456789').formattedPhone, '+919123456789');
    });
  });
}
