import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'package:accident_alert_app/controllers/driver_profile_controller.dart';
import 'package:accident_alert_app/models/api_exception.dart';
import 'package:accident_alert_app/models/driver_profile.dart';
import 'package:accident_alert_app/models/driver_profile_update.dart';
import 'package:accident_alert_app/services/api_client.dart';
import 'package:accident_alert_app/services/driver_profile_service.dart';
import 'package:accident_alert_app/storage/session_store.dart';

import '../helpers/profile_test_data.dart';

/// A stand-in for the real service that records what it was asked and answers
/// with whatever the test queued.
///
/// Extends [DriverProfileService] rather than introducing an interface for the
/// same reason the other controller fakes do: the controller depends on the
/// concrete type, and a fake of a narrower type would not prove the real
/// wiring. Its HTTP client throws, so a test that accidentally reached the
/// network fails loudly instead of hanging.
class FakeDriverProfileService extends DriverProfileService {
  FakeDriverProfileService()
    : super(
        apiClient: ApiClient(
          sessionStore: SessionStore(),
          baseUrl: 'http://127.0.0.1:1',
          httpClient: MockClient(
            (_) async => throw StateError('the fake must not hit the network'),
          ),
        ),
      );

  /// Every update the controller sent, in order.
  final List<DriverProfileUpdate> savedUpdates = <DriverProfileUpdate>[];

  /// How many reads the controller asked for.
  int loadCount = 0;

  final List<Object> _queuedReads = <Object>[];
  final List<Object> _queuedSaves = <Object>[];

  /// The profile returned when nothing has been queued.
  DriverProfile defaultProfile = sampleProfile();

  /// When set, the next read waits for this before answering.
  Completer<void>? readGate;

  /// When set, the next save waits for this before answering.
  Completer<void>? saveGate;

  void queueReadError(ApiException error) => _queuedReads.add(error);

  void queueSavedProfile(DriverProfile profile) => _queuedSaves.add(profile);

  void queueSaveError(ApiException error) => _queuedSaves.add(error);

  @override
  Future<DriverProfile> load() async {
    loadCount++;

    if (readGate != null) {
      await readGate!.future;
    }

    final Object answer = _queuedReads.isEmpty
        ? defaultProfile
        : _queuedReads.removeAt(0);

    if (answer is ApiException) {
      throw answer;
    }

    return answer as DriverProfile;
  }

  @override
  Future<DriverProfile> save(DriverProfileUpdate update) async {
    savedUpdates.add(update);

    if (saveGate != null) {
      await saveGate!.future;
    }

    final Object answer = _queuedSaves.isEmpty
        ? defaultProfile
        : _queuedSaves.removeAt(0);

    if (answer is ApiException) {
      throw answer;
    }

    return answer as DriverProfile;
  }
}

/// A profile built the same way the app builds one.
DriverProfile sampleProfile({String name = 'Rahul Sharma'}) {
  return DriverProfile.fromJson(driverProfileJson(name: name));
}

/// The update the edit form would build.
DriverProfileUpdate sampleUpdate({
  String name = 'Rahul S Sharma',
  String phone = '9876543210',
}) {
  return DriverProfileUpdate(name: name, phone: phone);
}

void main() {
  late FakeDriverProfileService fake;
  late DriverProfileController controller;

  setUp(() {
    fake = FakeDriverProfileService();
    controller = DriverProfileController(service: fake);
  });

  tearDown(() {
    controller.dispose();
  });

  test('before the first read it has no profile, no error and no flags', () {
    expect(controller.hasLoaded, isFalse);
    expect(controller.hasProfile, isFalse);
    expect(controller.profile, isNull);
    expect(controller.error, isNull);
    expect(controller.isLoading, isFalse);
    expect(controller.isSaving, isFalse);
  });

  group('load', () {
    test('reads once and holds the profile it got', () async {
      await controller.load();

      expect(fake.loadCount, 1);
      expect(controller.hasLoaded, isTrue);
      expect(controller.profile!.name, 'Rahul Sharma');
      expect(controller.error, isNull);
    });

    test('reports that a read is in flight while it is', () async {
      fake.readGate = Completer<void>();

      final Future<void> pending = controller.load();
      await Future<void>.delayed(Duration.zero);

      expect(controller.isLoading, isTrue);
      expect(controller.hasLoaded, isFalse);

      fake.readGate!.complete();
      await pending;

      expect(controller.isLoading, isFalse);
      expect(controller.hasLoaded, isTrue);
    });

    test('does not start a second read while one is in flight', () async {
      fake.readGate = Completer<void>();

      final Future<void> first = controller.load();
      await Future<void>.delayed(Duration.zero);
      await controller.load();

      fake.readGate!.complete();
      await first;

      expect(
        fake.loadCount,
        1,
        reason: 'a pull-to-refresh on top of the initial load is not two reads',
      );
    });

    test('notifies listeners when a read completes', () async {
      int notifications = 0;
      void listener() => notifications++;
      controller.addListener(listener);
      addTearDown(() => controller.removeListener(listener));

      await controller.load();

      expect(notifications, greaterThan(0));
    });

    test('a failed read is recorded and not thrown', () async {
      fake.queueReadError(
        const ApiException(
          kind: ApiFailureKind.network,
          message: 'Could not reach the server.',
        ),
      );

      await controller.load();

      expect(controller.hasError, isTrue);
      expect(controller.error!.kind, ApiFailureKind.network);
      expect(controller.hasProfile, isFalse);
      expect(controller.hasLoaded, isTrue);
    });

    test('a failed refresh keeps the last good profile on screen', () async {
      await controller.load();

      fake.queueReadError(
        const ApiException(
          kind: ApiFailureKind.timeout,
          message: 'The server took too long to answer.',
        ),
      );
      await controller.load();

      // Blanking the driver's own name on a network blip is worse than showing
      // details that are a minute stale.
      expect(controller.profile!.name, 'Rahul Sharma');
      expect(controller.hasError, isTrue);
    });

    test('a 401 is a sign-in problem, not a retry', () async {
      fake.queueReadError(
        const ApiException(
          kind: ApiFailureKind.unauthorized,
          message: 'Your session is no longer valid.',
          statusCode: 401,
        ),
      );

      await controller.load();

      expect(controller.requiresSignIn, isTrue);
      expect(controller.isRetryable, isFalse);
    });

    test('a 5xx is retryable and does not require signing in again', () async {
      fake.queueReadError(
        const ApiException(
          kind: ApiFailureKind.server,
          message: 'The server ran into a problem.',
          statusCode: 500,
        ),
      );

      await controller.load();

      expect(controller.requiresSignIn, isFalse);
      expect(controller.isRetryable, isTrue);
    });
  });

  group('save', () {
    test('sends the update and folds the stored profile in', () async {
      await controller.load();

      fake.queueSavedProfile(sampleProfile(name: 'Rahul S Sharma'));
      final bool saved = await controller.save(sampleUpdate());

      expect(saved, isTrue);
      expect(fake.savedUpdates.single.name, 'Rahul S Sharma');
      expect(
        controller.profile!.name,
        'Rahul S Sharma',
        reason: 'the screen must show what the server stored',
      );
      expect(controller.hasError, isFalse);
    });

    test('reports that a save is in flight, and only that', () async {
      fake.saveGate = Completer<void>();

      final Future<bool> pending = controller.save(sampleUpdate());
      await Future<void>.delayed(Duration.zero);

      expect(controller.isSaving, isTrue);
      // A write is not a read: the screen's spinner belongs to the read path,
      // and lighting it up for a save would blank the form.
      expect(controller.isLoading, isFalse);

      fake.saveGate!.complete();
      await pending;

      expect(controller.isSaving, isFalse);
    });

    test('does not send a second save while one is in flight', () async {
      fake.saveGate = Completer<void>();

      final Future<bool> first = controller.save(sampleUpdate());
      await Future<void>.delayed(Duration.zero);

      final bool second = await controller.save(
        sampleUpdate(name: 'Someone Else'),
      );

      fake.saveGate!.complete();
      await first;

      expect(second, isFalse);
      expect(fake.savedUpdates, hasLength(1));
    });

    test('a rejected save returns false and keeps the old values', () async {
      await controller.load();

      fake.queueSaveError(
        const ApiException(
          kind: ApiFailureKind.duplicate,
          message: 'Phone already registered: 9123456789',
          statusCode: 409,
        ),
      );

      final bool saved = await controller.save(
        sampleUpdate(phone: '9123456789'),
      );

      expect(saved, isFalse);
      expect(controller.error!.kind, ApiFailureKind.duplicate);
      expect(
        controller.profile!.phone,
        '9876543210',
        reason: 'the save did not happen, so the old values still hold',
      );
    });

    test('a validation failure is an ordinary state, not a crash', () async {
      fake.queueSaveError(
        const ApiException(
          kind: ApiFailureKind.validation,
          message: 'Phone must be exactly 10 digits',
          statusCode: 400,
          fieldErrors: <String, String>{
            'phone': 'Phone must be exactly 10 digits',
          },
        ),
      );

      final bool saved = await controller.save(sampleUpdate(phone: '123'));

      expect(saved, isFalse);
      expect(controller.error!.fieldErrors, <String, String>{
        'phone': 'Phone must be exactly 10 digits',
      });
    });

    test('a successful save clears an earlier error', () async {
      fake.queueReadError(
        const ApiException(kind: ApiFailureKind.server, message: 'boom'),
      );
      await controller.load();
      expect(controller.hasError, isTrue);

      await controller.save(sampleUpdate());

      expect(controller.hasError, isFalse);
      expect(controller.hasLoaded, isTrue);
      expect(controller.hasProfile, isTrue);
    });
  });

  group('clearError', () {
    test('drops the error without touching the profile', () async {
      await controller.load();

      fake.queueSaveError(
        const ApiException(kind: ApiFailureKind.server, message: 'boom'),
      );
      await controller.save(sampleUpdate());
      expect(controller.hasError, isTrue);

      controller.clearError();

      expect(controller.hasError, isFalse);
      expect(controller.profile!.name, 'Rahul Sharma');
    });

    test('is a no-op when there is nothing to clear', () {
      int notifications = 0;
      void listener() => notifications++;
      controller.addListener(listener);
      addTearDown(() => controller.removeListener(listener));

      controller.clearError();

      expect(notifications, 0);
    });
  });

  test('a read that completes after dispose does not throw', () async {
    final DriverProfileController scoped = DriverProfileController(
      service: fake,
    );

    fake.readGate = Completer<void>();

    final Future<void> pending = scoped.load();
    await Future<void>.delayed(Duration.zero);

    // The screen was popped while its read was still open.
    scoped.dispose();
    fake.readGate!.complete();

    await expectLater(pending, completes);
  });
}
