import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/driver_profile.dart';
import 'package:accident_alert_app/models/driver_profile_update.dart';

import '../helpers/auth_test_data.dart';
import '../helpers/profile_test_data.dart';

void main() {
  group('fromJson', () {
    test('parses a complete DriverProfileResponse', () {
      final DriverProfile profile = DriverProfile.fromJson(driverProfileJson());

      expect(profile.id, testDriverId);
      expect(profile.name, 'Rahul Sharma');
      expect(profile.email, testEmail);
      expect(profile.phone, '9876543210');
      expect(profile.deviceId, testDeviceId);
      expect(profile.vehicleNumber, 'MH-12-AB-1234');
      expect(profile.bloodGroup, 'B+');
      expect(profile.isActive, isTrue);
      expect(profile.registeredAt, DateTime.parse('2026-09-19T17:00:00'));
    });

    test('refuses a record without an id or an email', () {
      // Both are identity. A profile the app cannot identify is not something
      // it can render or update, so it fails loudly instead of drawing a card
      // with a blank row.
      expect(
        () => DriverProfile.fromJson(<String, dynamic>{'email': testEmail}),
        throwsFormatException,
      );
      expect(
        () => DriverProfile.fromJson(<String, dynamic>{'id': testDriverId}),
        throwsFormatException,
      );
      expect(
        () => DriverProfile.fromJson(<String, dynamic>{
          'id': testDriverId,
          'email': '',
        }),
        throwsFormatException,
      );
    });

    test('treats a numeric string id as missing rather than coercing it', () {
      expect(
        () => DriverProfile.fromJson(<String, dynamic>{
          'id': '$testDriverId',
          'email': testEmail,
        }),
        throwsFormatException,
      );
    });

    test('blank optional text becomes null, not an empty string', () {
      final DriverProfile profile = DriverProfile.fromJson(
        driverProfileJson(vehicleNumber: '   ', bloodGroup: ''),
      );

      // The display screen keys "Not provided" off null; an empty string would
      // render as a blank row instead.
      expect(profile.vehicleNumber, isNull);
      expect(profile.bloodGroup, isNull);
      expect(profile.hasVehicleNumber, isFalse);
      expect(profile.hasBloodGroup, isFalse);
    });

    test('defaults a missing isActive to true', () {
      final Map<String, dynamic> json = driverProfileJson()
        ..remove('isActive')
        ..remove('registeredAt');

      final DriverProfile profile = DriverProfile.fromJson(json);

      expect(profile.isActive, isTrue);
      expect(profile.registeredAt, isNull);
    });

    test('a deactivated account is read as such', () {
      final DriverProfile profile = DriverProfile.fromJson(
        driverProfileJson(isActive: false),
      );

      expect(profile.isActive, isFalse);
    });

    test('an unparseable registeredAt is null, not a crash', () {
      final DriverProfile profile = DriverProfile.fromJson(
        driverProfileJson(registeredAt: 'not a date'),
      );

      expect(profile.registeredAt, isNull);
      expect(profile.name, 'Rahul Sharma');
    });
  });

  group('toUpdate', () {
    test('sends the four editable fields in the backend shape', () {
      final DriverProfileUpdate update = DriverProfile.fromJson(
        driverProfileJson(),
      ).toUpdate();

      expect(update.name, 'Rahul Sharma');
      expect(update.phone, '9876543210');
      expect(update.vehicleNumber, 'MH-12-AB-1234');
      expect(update.bloodGroup, 'B+');
    });

    test('sends an unset optional field as an empty string', () {
      final DriverProfileUpdate update = DriverProfile.fromJson(
        driverProfileJson(vehicleNumber: null, bloodGroup: null),
      ).toUpdate();

      // The backend reads "" as "clear this". A missing key would be
      // indistinguishable from a client that never knew the field existed.
      expect(update.toJson(), <String, dynamic>{
        'name': 'Rahul Sharma',
        'phone': '9876543210',
        'vehicleNumber': '',
        'bloodGroup': '',
      });
    });

    test('never includes id, email, deviceId, password or isActive', () {
      final Map<String, dynamic> json = DriverProfile.fromJson(
        driverProfileJson(),
      ).toUpdate().toJson();

      expect(json.keys.toList(), <String>[
        'name',
        'phone',
        'vehicleNumber',
        'bloodGroup',
      ]);
    });

    test('trims every value before it is sent', () {
      final DriverProfileUpdate update = DriverProfileUpdate(
        name: '  Rahul Sharma ',
        phone: ' 9876543210 ',
        vehicleNumber: ' MH-12-AB-1234 ',
        bloodGroup: ' B+ ',
      );

      expect(update.toJson(), <String, dynamic>{
        'name': 'Rahul Sharma',
        'phone': '9876543210',
        'vehicleNumber': 'MH-12-AB-1234',
        'bloodGroup': 'B+',
      });
    });
  });

  group('copyWith', () {
    test('replaces only the fields it is given', () {
      final DriverProfile profile = DriverProfile.fromJson(driverProfileJson())
          .copyWith(name: 'Rahul S Sharma', bloodGroup: 'O+');

      expect(profile.name, 'Rahul S Sharma');
      expect(profile.bloodGroup, 'O+');
      expect(profile.phone, '9876543210');
      expect(profile.email, testEmail);
      expect(profile.deviceId, testDeviceId);
      expect(profile.id, testDriverId);
    });
  });
}
