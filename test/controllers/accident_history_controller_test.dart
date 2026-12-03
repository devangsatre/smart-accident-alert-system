import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'package:accident_alert_app/controllers/accident_history_controller.dart';
import 'package:accident_alert_app/models/accident_history_entry.dart';
import 'package:accident_alert_app/models/api_exception.dart';
import 'package:accident_alert_app/services/accident_history_service.dart';
import 'package:accident_alert_app/services/api_client.dart';
import 'package:accident_alert_app/storage/session_store.dart';

/// A stand-in for the real service that records what it was asked and answers
/// with whatever the test queued.
///
/// Extends [AccidentHistoryService] rather than introducing an interface, for
/// the same reason the delivery controller's fake does: the controller depends
/// on the concrete type, and a fake of a narrower type would not prove the real
/// wiring.
class FakeAccidentHistoryService extends AccidentHistoryService {
  FakeAccidentHistoryService()
    : super(
        apiClient: ApiClient(
          sessionStore: SessionStore(),
          baseUrl: 'http://127.0.0.1:1',
          // Never reached: every read is answered by [historyFor] below.
          httpClient: MockClient(
            (_) async => throw StateError('the fake must not hit the network'),
          ),
        ),
      );

  /// Every driver id the controller asked about, in order.
  final List<int> requestedDriverIds = <int>[];

  /// Answers to hand back, one per call, consumed in order.
  final List<Object> _queued = <Object>[];

  /// The rows returned when nothing has been queued.
  List<AccidentHistoryEntry> defaultEntries = const <AccidentHistoryEntry>[];

  /// When set, the next read waits for this before answering.
  Completer<void>? gate;

  /// Queues a successful read returning [entries].
  void queueEntries(List<AccidentHistoryEntry> entries) => _queued.add(entries);

  /// Queues a failed read throwing [error].
  void queueError(ApiException error) => _queued.add(error);

  @override
  Future<List<AccidentHistoryEntry>> historyFor(int driverId) async {
    requestedDriverIds.add(driverId);

    if (gate != null) {
      await gate!.future;
    }

    final Object answer = _queued.isEmpty
        ? defaultEntries
        : _queued.removeAt(0);

    if (answer is ApiException) {
      throw answer;
    }

    return answer as List<AccidentHistoryEntry>;
  }
}

/// Builds an entry directly, so the state tests do not depend on the fixtures.
AccidentHistoryEntry entry(int id, {DateTime? detectedAt}) {
  return AccidentHistoryEntry(
    id: id,
    driverId: 7,
    detectedAt: detectedAt ?? DateTime(2026, 9, 19, 17, 0, 0),
  );
}

/// The ids of [entries], for order-sensitive assertions.
List<int> idsOf(List<AccidentHistoryEntry> entries) =>
    entries.map((AccidentHistoryEntry e) => e.id).toList();

void main() {
  late FakeAccidentHistoryService fake;
  late AccidentHistoryController controller;

  setUp(() {
    fake = FakeAccidentHistoryService();
    controller = AccidentHistoryController(service: fake, driverId: 7);
  });

  tearDown(() {
    controller.dispose();
  });

  group('before the first read', () {
    test('has not loaded, is not empty, and has no error', () {
      expect(controller.hasLoaded, isFalse);
      expect(controller.isEmpty, isFalse, reason: 'nothing has been asked yet');
      expect(controller.entries, isEmpty);
      expect(controller.error, isNull);
      expect(controller.isLoading, isFalse);
    });
  });

  group('load', () {
    test('reads for the session driver, not a user-supplied id', () async {
      fake.defaultEntries = <AccidentHistoryEntry>[entry(42)];

      await controller.load();

      expect(fake.requestedDriverIds, <int>[7]);
      expect(controller.entries.single.id, 42);
      expect(controller.hasLoaded, isTrue);
      expect(controller.hasError, isFalse);
    });

    test('a successful read of nothing is empty, not a failure', () async {
      fake.defaultEntries = const <AccidentHistoryEntry>[];

      await controller.load();

      expect(controller.hasLoaded, isTrue);
      expect(controller.isEmpty, isTrue);
      expect(controller.hasError, isFalse);
    });

    test('reports that a read is in flight while it is', () async {
      fake.gate = Completer<void>();
      fake.defaultEntries = <AccidentHistoryEntry>[entry(42)];

      final Future<void> pending = controller.load();
      await Future<void>.delayed(Duration.zero);

      expect(controller.isLoading, isTrue);
      expect(controller.hasLoaded, isFalse);

      fake.gate!.complete();
      await pending;

      expect(controller.isLoading, isFalse);
      expect(controller.hasLoaded, isTrue);
    });

    test('does not start a second read while one is in flight', () async {
      fake.gate = Completer<void>();

      final Future<void> first = controller.load();
      await Future<void>.delayed(Duration.zero);
      await controller.load();

      fake.gate!.complete();
      await first;

      expect(
        fake.requestedDriverIds,
        <int>[7],
        reason: 'a pull-to-refresh on top of the initial load is not two reads',
      );
    });

    test('is repeatable, unlike the report path', () async {
      fake.defaultEntries = <AccidentHistoryEntry>[entry(42)];

      await controller.load();
      await controller.load();
      await controller.load();

      expect(fake.requestedDriverIds, <int>[7, 7, 7]);
    });

    test('replaces the rows on a successful refresh', () async {
      fake.queueEntries(<AccidentHistoryEntry>[entry(42)]);
      await controller.load();

      fake.queueEntries(<AccidentHistoryEntry>[entry(43), entry(42)]);
      await controller.load();

      expect(idsOf(controller.entries), <int>[43, 42]);
    });

    test('notifies listeners when a read completes', () async {
      fake.defaultEntries = <AccidentHistoryEntry>[entry(42)];

      int notifications = 0;
      void listener() => notifications++;
      controller.addListener(listener);
      addTearDown(() => controller.removeListener(listener));

      await controller.load();

      expect(notifications, greaterThan(0));
    });
  });

  group('a failed read', () {
    test('is recorded as an error and not thrown', () async {
      fake.queueError(
        const ApiException(
          kind: ApiFailureKind.network,
          message: 'The server could not be reached.',
        ),
      );

      await controller.load();

      expect(controller.hasError, isTrue);
      expect(controller.error!.kind, ApiFailureKind.network);
      expect(controller.hasLoaded, isTrue);
      expect(
        controller.isEmpty,
        isFalse,
        reason: 'a failure is not an empty log',
      );
    });

    test('keeps the last good rows on screen', () async {
      fake.queueEntries(<AccidentHistoryEntry>[entry(42), entry(43)]);
      await controller.load();

      fake.queueError(
        const ApiException(
          kind: ApiFailureKind.timeout,
          message: 'The server took too long to answer.',
        ),
      );
      await controller.load();

      // Blanking a crash log on a network blip is worse than showing rows that
      // are a minute stale.
      expect(idsOf(controller.entries), <int>[42, 43]);
      expect(controller.hasError, isTrue);
    });

    test('is forgotten once a later read succeeds', () async {
      fake.queueError(
        const ApiException(kind: ApiFailureKind.server, message: 'boom'),
      );
      await controller.load();
      expect(controller.hasError, isTrue);

      fake.queueEntries(<AccidentHistoryEntry>[entry(42)]);
      await controller.load();

      expect(controller.hasError, isFalse);
      expect(controller.entries.single.id, 42);
    });

    test('a 403 is a sign-in problem, not a retry', () async {
      fake.queueError(
        const ApiException(
          kind: ApiFailureKind.unauthorized,
          message: 'You can only act on your own driver account.',
          statusCode: 403,
        ),
      );

      await controller.load();

      expect(controller.requiresSignIn, isTrue);
      expect(controller.isRetryable, isFalse);
    });

    test('a 5xx is retryable and does not require signing in again', () async {
      fake.queueError(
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

  test('a read that completes after dispose does not throw', () async {
    final AccidentHistoryController scoped = AccidentHistoryController(
      service: fake,
      driverId: 7,
    );

    fake.gate = Completer<void>();
    fake.defaultEntries = <AccidentHistoryEntry>[entry(42)];

    final Future<void> pending = scoped.load();
    await Future<void>.delayed(Duration.zero);

    // The screen was popped while its read was still open.
    scoped.dispose();
    fake.gate!.complete();

    await expectLater(pending, completes);
  });
}
