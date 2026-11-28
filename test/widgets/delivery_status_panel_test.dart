import 'dart:async';

import 'package:flutter/material.dart';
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
import 'package:accident_alert_app/widgets/delivery_status_panel.dart';

/// A service the panel's controller reads from, driven entirely by the test.
///
/// Extends the production class so the panel is exercised against the real
/// constructor shape; every network call is short-circuited in [statusFor].
class StubService extends AccidentDeliveryService {
  StubService()
    : super(
        apiClient: ApiClient(
          sessionStore: SessionStore(),
          baseUrl: 'http://127.0.0.1:1',
          httpClient: MockClient(
            (_) async => throw StateError('the stub does not use the network'),
          ),
        ),
      );

  final List<Object> _queued = <Object>[];

  /// When set, the next read waits for this before answering.
  Completer<void>? gate;

  void queueStatus(AccidentDeliveryStatus status) => _queued.add(status);

  void queueError(ApiException error) => _queued.add(error);

  @override
  Future<AccidentDeliveryStatus> statusFor(int accidentId) async {
    final Completer<void>? pending = gate;
    if (pending != null) {
      await pending.future;
    }

    final Object? answer = _queued.isEmpty ? null : _queued.removeAt(0);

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

/// One attempted delivery, with the outcome the panel has to word.
AlertDelivery delivery({
  int id = 1,
  AlertChannel channel = AlertChannel.sms,
  AlertDeliveryOutcome outcome = AlertDeliveryOutcome.sent,
  String recipient = '9123456789',
  String? detail,
}) {
  return AlertDelivery(
    id: id,
    channel: channel,
    outcome: outcome,
    recipient: recipient,
    detail: detail,
  );
}

/// A status built from [deliveries], with the counts recomputed the way the
/// backend would send them.
AccidentDeliveryStatus statusOf(List<AlertDelivery> deliveries) {
  int count(AlertDeliveryOutcome outcome) =>
      deliveries.where((AlertDelivery d) => d.outcome == outcome).length;

  return AccidentDeliveryStatus(
    accidentId: 42,
    accidentStatus: 'ALERT_SENT',
    alertSent: true,
    deliveries: deliveries,
    sentCount: count(AlertDeliveryOutcome.sent),
    failedCount: count(AlertDeliveryOutcome.failed),
    skippedCount: count(AlertDeliveryOutcome.skipped),
  );
}

/// Pumps the panel over [controller], rebuilding it on every notification the
/// way the monitoring screen does.
Future<void> pumpPanel(
  WidgetTester tester,
  AccidentDeliveryController controller,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ListenableBuilder(
            listenable: controller,
            builder: (BuildContext context, Widget? child) =>
                DeliveryStatusPanel(controller: controller),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('with no accident yet', () {
    testWidgets('says a report has to happen first and offers no read', (
      WidgetTester tester,
    ) async {
      final StubService service = StubService();
      final AccidentDeliveryController controller = AccidentDeliveryController(
        service: service,
      );
      addTearDown(controller.dispose);

      await pumpPanel(tester, controller);

      expect(find.text('What was delivered'), findsOneWidget);
      expect(find.textContaining('Report an accident first'), findsOneWidget);
      expect(find.text('Read the record'), findsNothing);
    });
  });

  group('with an accident but nothing read', () {
    testWidgets('offers the read and says nothing has been asked yet', (
      WidgetTester tester,
    ) async {
      final StubService service = StubService();
      final AccidentDeliveryController controller = AccidentDeliveryController(
        service: service,
      );
      addTearDown(controller.dispose);

      controller.setAccident(42);
      await pumpPanel(tester, controller);

      expect(find.textContaining('Nothing has been read yet'), findsOneWidget);
      expect(find.text('Read the record'), findsOneWidget);
    });

    testWidgets('shows a spinner while the read is open', (
      WidgetTester tester,
    ) async {
      final StubService service = StubService();
      final AccidentDeliveryController controller = AccidentDeliveryController(
        service: service,
      );
      addTearDown(controller.dispose);

      service.gate = Completer<void>();
      service.queueStatus(statusOf(<AlertDelivery>[delivery()]));
      controller.setAccident(42);
      await pumpPanel(tester, controller);

      unawaited(controller.refresh());
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      service.gate!.complete();
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });

  group('a reading', () {
    testWidgets('shows each attempt with its channel and outcome', (
      WidgetTester tester,
    ) async {
      final StubService service = StubService();
      final AccidentDeliveryController controller = AccidentDeliveryController(
        service: service,
      );
      addTearDown(controller.dispose);

      service.queueStatus(
        statusOf(<AlertDelivery>[
          delivery(id: 1, recipient: '9123456789'),
          delivery(
            id: 2,
            channel: AlertChannel.ambulanceCall,
            recipient: '+919529470627',
          ),
        ]),
      );
      controller.setAccident(42);
      await pumpPanel(tester, controller);

      await controller.refresh();
      await tester.pumpAndSettle();

      expect(find.text('SMS'), findsOneWidget);
      expect(find.text('Ambulance call'), findsOneWidget);
      expect(find.text('9123456789'), findsOneWidget);
      expect(find.text('+919529470627'), findsOneWidget);
      // The counts are one line joined from the non-zero ones, so they are
      // matched as a substring rather than as a standalone widget.
      expect(find.textContaining('2 sent'), findsOneWidget);
    });

    testWidgets('paints a failure with the provider reason and a warning', (
      WidgetTester tester,
    ) async {
      final StubService service = StubService();
      final AccidentDeliveryController controller = AccidentDeliveryController(
        service: service,
      );
      addTearDown(controller.dispose);

      service.queueStatus(
        statusOf(<AlertDelivery>[
          delivery(id: 1),
          delivery(
            id: 2,
            channel: AlertChannel.email,
            outcome: AlertDeliveryOutcome.failed,
            recipient: 'priya@gmail.com',
            detail: 'The mail server refused the message.',
          ),
        ]),
      );
      controller.setAccident(42);
      await pumpPanel(tester, controller);

      await controller.refresh();
      await tester.pumpAndSettle();

      expect(find.text('Some attempts were refused'), findsOneWidget);
      expect(find.text('The mail server refused the message.'), findsOneWidget);
      expect(find.textContaining('1 failed'), findsOneWidget);
      expect(find.text('Failed'), findsOneWidget);
    });

    testWidgets('a skipped channel is never shown as a failure', (
      WidgetTester tester,
    ) async {
      final StubService service = StubService();
      final AccidentDeliveryController controller = AccidentDeliveryController(
        service: service,
      );
      addTearDown(controller.dispose);

      service.queueStatus(
        statusOf(<AlertDelivery>[
          delivery(id: 1),
          delivery(
            id: 2,
            channel: AlertChannel.whatsapp,
            outcome: AlertDeliveryOutcome.skipped,
            detail: 'This contact has no WhatsApp number.',
          ),
        ]),
      );
      controller.setAccident(42);
      await pumpPanel(tester, controller);

      await controller.refresh();
      await tester.pumpAndSettle();

      expect(find.textContaining('1 skipped'), findsOneWidget);
      expect(find.text('Skipped'), findsOneWidget);
      expect(
        find.text('Some attempts were refused'),
        findsNothing,
        reason: 'a skipped channel is not an outage',
      );
    });

    testWidgets('an empty list reads as nothing sent yet', (
      WidgetTester tester,
    ) async {
      final StubService service = StubService();
      final AccidentDeliveryController controller = AccidentDeliveryController(
        service: service,
      );
      addTearDown(controller.dispose);

      service.queueStatus(
        const AccidentDeliveryStatus(
          accidentId: 42,
          accidentStatus: 'CONFIRMING',
          alertSent: false,
          deliveries: <AlertDelivery>[],
        ),
      );
      controller.setAccident(42);
      await pumpPanel(tester, controller);

      await controller.refresh();
      await tester.pumpAndSettle();

      expect(find.text('Nothing sent yet'), findsOneWidget);
      expect(
        find.textContaining('has not attempted to tell anyone'),
        findsOneWidget,
      );
    });
  });

  group('a failed read', () {
    testWidgets('shows the error and says nothing can be claimed', (
      WidgetTester tester,
    ) async {
      final StubService service = StubService();
      final AccidentDeliveryController controller = AccidentDeliveryController(
        service: service,
      );
      addTearDown(controller.dispose);

      service.queueError(
        const ApiException(
          kind: ApiFailureKind.network,
          message: 'The server could not be reached.',
        ),
      );
      controller.setAccident(42);
      await pumpPanel(tester, controller);

      await controller.refresh();
      await tester.pumpAndSettle();

      expect(find.text('Could not read the delivery record'), findsOneWidget);
      expect(find.textContaining('could not be read at all'), findsOneWidget);
    });

    testWidgets('keeps the last good reading visible beside the error', (
      WidgetTester tester,
    ) async {
      final StubService service = StubService();
      final AccidentDeliveryController controller = AccidentDeliveryController(
        service: service,
      );
      addTearDown(controller.dispose);

      service.queueStatus(statusOf(<AlertDelivery>[delivery()]));
      service.queueError(
        const ApiException(
          kind: ApiFailureKind.timeout,
          message: 'The server took too long to answer.',
        ),
      );
      controller.setAccident(42);
      await pumpPanel(tester, controller);

      await controller.refresh();
      await tester.pumpAndSettle();
      expect(find.textContaining('1 sent'), findsOneWidget);

      await controller.refresh();
      await tester.pumpAndSettle();

      expect(find.text('Could not read the delivery record'), findsOneWidget);
      expect(find.textContaining('may be out of date'), findsOneWidget);
      expect(
        find.textContaining('1 sent'),
        findsOneWidget,
        reason: 'a stale figure beats a blank panel mid-incident',
      );
    });
  });

  testWidgets('the read button refreshes a reading that already exists', (
    WidgetTester tester,
  ) async {
    final StubService service = StubService();
    final AccidentDeliveryController controller = AccidentDeliveryController(
      service: service,
    );
    addTearDown(controller.dispose);

    service.queueStatus(statusOf(<AlertDelivery>[delivery()]));
    controller.setAccident(42);
    await pumpPanel(tester, controller);

    await controller.refresh();
    await tester.pumpAndSettle();

    expect(find.text('Refresh the record'), findsOneWidget);
    expect(find.text('Read the record'), findsNothing);
  });
}
