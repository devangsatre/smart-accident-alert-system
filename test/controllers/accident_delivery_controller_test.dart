import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'package:accident_alert_app/controllers/accident_delivery_controller.dart';
import 'package:accident_alert_app/models/accident_delivery_status.dart';
import 'package:accident_alert_app/models/alert_channel.dart';
import 'package:accident_alert_app/models/alert_delivery.dart';
import 'package:accident_alert_app/models/alert_delivery_outcome.dart';
import 'package:accident_alert_app/models/api_exception.dart';
import 'package:accident_alert_app/services/accident_delivery_service.dart';
import 'package:accident_alert_app/services/api_client.dart';
import 'package:accident_alert_app/storage/session_store.dart';

/// A stand-in for the real service that records what it was asked and answers
/// with whatever the test queued.
///
/// Extending [AccidentDeliveryService] rather than defining a new interface
/// keeps the production type unchanged: the controller depends on the concrete
/// class, and a fake of a narrower type would not prove the real wiring.
class FakeAccidentDeliveryService extends AccidentDeliveryService {
  FakeAccidentDeliveryService()
    : super(
        apiClient: ApiClient(
          sessionStore: SessionStore(),
          baseUrl: 'http://127.0.0.1:1',
          // Never reached: every read is answered by [statusFor] below. Kept
          // non-null only so the superclass constructor is satisfied.
          httpClient: MockClient(
            (_) async =>
                throw StateError('the fake should not hit the network'),
          ),
        ),
      );

  /// Every accident id the controller asked about, in order.
  final List<int> requestedIds = <int>[];

  /// Answers to hand back, one per call, consumed in order.
  final List<Object> _queued = <Object>[];

  /// The status returned when nothing has been queued.
  AccidentDeliveryStatus? defaultStatus;

  /// When set, the next read waits for this before answering.
  Completer<void>? gate;

  /// Queues a successful read returning [status].
  void queueStatus(AccidentDeliveryStatus status) => _queued.add(status);

  /// Queues a failed read throwing [error].
  void queueError(ApiException error) => _queued.add(error);

  @override
  Future<AccidentDeliveryStatus> statusFor(int accidentId) async {
    requestedIds.add(accidentId);

    final Completer<void>? pending = gate;
    if (pending != null) {
      await pending.future;
    }

    final Object? answer = _queued.isEmpty
        ? defaultStatus
        : _queued.removeAt(0);

    if (answer is ApiException) {
      throw answer;
    }

    if (answer is AccidentDeliveryStatus) {
      return answer;
    }

    throw const ApiException(
      kind: ApiFailureKind.unknown,
      message: 'The test did not queue an answer.',
    );
  }
}

/// A status with [sent] accepted SMS attempts, built directly so the state
/// tests do not depend on the JSON fixtures.
AccidentDeliveryStatus statusWith(int accidentId, {int sent = 1}) {
  return AccidentDeliveryStatus(
    accidentId: accidentId,
    deliveries: <AlertDelivery>[
      for (int i = 1; i <= sent; i++)
        AlertDelivery(
          id: i,
          channel: AlertChannel.sms,
          outcome: AlertDeliveryOutcome.sent,
          recipient: '912345678$i',
        ),
    ],
    sentCount: sent,
  );
}

void main() {
  late FakeAccidentDeliveryService fake;
  late AccidentDeliveryController controller;

  setUp(() {
    fake = FakeAccidentDeliveryService();
    controller = AccidentDeliveryController(service: fake);
  });

  tearDown(() {
    controller.dispose();
  });

  group('before an accident is set', () {
    test('has nothing to say and does not call the server', () async {
      expect(controller.accidentId, isNull);
      expect(controller.hasStatus, isFalse);
      expect(controller.status, isNull);

      await controller.refresh();

      expect(fake.requestedIds, isEmpty);
      expect(controller.hasStatus, isFalse);
    });
  });

  group('refresh', () {
    test('reads the status for the accident it is pointed at', () async {
      fake.defaultStatus = statusWith(42);
      controller.setAccident(42);

      await controller.refresh();

      expect(fake.requestedIds, <int>[42]);
      expect(controller.hasStatus, isTrue);
      expect(controller.status!.accidentId, 42);
      expect(controller.hasError, isFalse);
    });

    test('is repeatable, unlike a report', () async {
      controller.setAccident(7);
      fake.defaultStatus = statusWith(7);

      await controller.refresh();
      await controller.refresh();
      await controller.refresh();

      expect(fake.requestedIds, <int>[7, 7, 7]);
    });

    test('reports that a read is in flight while it is', () async {
      controller.setAccident(42);
      fake.defaultStatus = statusWith(42);
      fake.gate = Completer<void>();

      final Future<void> pending = controller.refresh();
      await Future<void>.delayed(Duration.zero);

      expect(controller.isLoading, isTrue);

      fake.gate!.complete();
      await pending;

      expect(controller.isLoading, isFalse);
    });

    test('does not start a second read while one is in flight', () async {
      controller.setAccident(42);
      fake.defaultStatus = statusWith(42);
      fake.gate = Completer<void>();

      final Future<void> first = controller.refresh();
      await Future<void>.delayed(Duration.zero);
      await controller.refresh();

      fake.gate!.complete();
      await first;

      expect(fake.requestedIds, <int>[42]);
    });
  });

  group('a failed read', () {
    test('is recorded as an error and not thrown', () async {
      controller.setAccident(42);
      fake.queueError(
        const ApiException(
          kind: ApiFailureKind.network,
          message: 'The server could not be reached.',
        ),
      );

      await controller.refresh();

      expect(controller.hasError, isTrue);
      expect(controller.error!.kind, ApiFailureKind.network);
      expect(controller.status, isNull);
    });

    test('keeps the last good reading on screen', () async {
      controller.setAccident(42);
      fake.queueStatus(statusWith(42, sent: 2));
      await controller.refresh();
      final AccidentDeliveryStatus good = controller.status!;

      fake.queueError(
        const ApiException(
          kind: ApiFailureKind.timeout,
          message: 'The server took too long to answer.',
        ),
      );
      await controller.refresh();

      // The last known-good figures survive beside the error: a stale panel is
      // more useful during an incident than a blank one.
      expect(controller.status, same(good));
      expect(controller.hasError, isTrue);
    });

    test('is forgotten once a later read succeeds', () async {
      controller.setAccident(42);
      fake.queueError(
        const ApiException(kind: ApiFailureKind.server, message: 'boom'),
      );
      await controller.refresh();
      expect(controller.hasError, isTrue);

      fake.queueStatus(statusWith(42));
      await controller.refresh();

      expect(controller.hasError, isFalse);
    });
  });

  group('setAccident', () {
    test('clears the previous accident reading', () async {
      controller.setAccident(42);
      fake.queueStatus(statusWith(42));
      await controller.refresh();
      expect(controller.hasStatus, isTrue);

      controller.setAccident(43);

      expect(controller.accidentId, 43);
      expect(controller.status, isNull);
      expect(controller.hasError, isFalse);
    });

    test('does nothing when the id has not changed', () async {
      controller.setAccident(42);
      fake.queueStatus(statusWith(42));
      await controller.refresh();

      int notifications = 0;
      void listener() => notifications++;
      controller.addListener(listener);
      addTearDown(() => controller.removeListener(listener));

      controller.setAccident(42);

      expect(controller.hasStatus, isTrue);
      expect(notifications, 0);
    });

    test('can be cleared back to no accident', () async {
      controller.setAccident(42);
      fake.queueStatus(statusWith(42));
      await controller.refresh();

      controller.setAccident(null);

      expect(controller.accidentId, isNull);
      expect(controller.status, isNull);
    });

    test('drops a response that arrives for a previous accident', () async {
      controller.setAccident(42);
      fake.defaultStatus = statusWith(42);
      fake.gate = Completer<void>();

      final Future<void> stale = controller.refresh();
      await Future<void>.delayed(Duration.zero);

      // The driver moves to another crash while the first read is still open.
      controller.setAccident(43);
      fake.gate!.complete();
      await stale;

      expect(
        controller.status,
        isNull,
        reason:
            'the answer describes an accident this controller no longer owns',
      );
    });
  });

  test('notifies listeners when a read completes', () async {
    controller.setAccident(42);
    fake.defaultStatus = statusWith(42);

    int notifications = 0;
    void listener() => notifications++;
    controller.addListener(listener);
    addTearDown(() => controller.removeListener(listener));

    await controller.refresh();

    expect(notifications, greaterThan(0));
  });
}
