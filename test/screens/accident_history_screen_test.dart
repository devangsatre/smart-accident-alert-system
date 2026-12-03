import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:accident_alert_app/app_services.dart';
import 'package:accident_alert_app/screens/accident_detail_screen.dart';
import 'package:accident_alert_app/screens/accident_history_screen.dart';
import 'package:accident_alert_app/sensors/alert_audio.dart';
import 'package:accident_alert_app/widgets/accident_history_card.dart';

import '../helpers/accident_test_data.dart';
import '../helpers/auth_test_data.dart';
import '../helpers/offline_tile_provider.dart';

/// The fake backend behind the screen.
///
/// The screen is exercised through the real `AccidentHistoryService` and
/// `AccidentHistoryController` - only the socket is faked - so these tests
/// cover the whole read path rather than a stubbed-out middle of it.
class HistoryBackend {
  /// Replies to hand back in order: a `String` (200), a `Map` with `status` and
  /// `body`, or a `ClientException` to throw.
  final List<Object> _replies = <Object>[];

  /// Every request that reached the fake socket.
  final List<http.Request> requests = <http.Request>[];

  /// When set, the next request waits for this before answering.
  Completer<void>? gate;

  /// Queues a JSON body answered with a 200.
  void queueBody(String body) => _replies.add(body);

  /// Queues a status code and body.
  void queueResponse(int statusCode, String body) =>
      _replies.add(<String, Object>{'status': statusCode, 'body': body});

  /// Queues a thrown [http.ClientException].
  void queueTransportFailure() =>
      _replies.add(http.ClientException('connection refused'));

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);

    if (gate != null) {
      await gate!.future;
    }

    final Object reply = _replies.isEmpty
        ? accidentHistoryBody()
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

/// Pumps the history screen over [backend] as the signed-in driver.
Future<void> pumpHistory(WidgetTester tester, HistoryBackend backend) async {
  tester.view.physicalSize = const Size(420, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final AppServices services = AppServices(
    secureStorage: const FlutterSecureStorage(),
    httpClient: MockClient(backend.handle),
    baseUrl: 'http://10.0.2.2:8081',
    // Silent on purpose: a real TTS engine in a widget test touches a platform
    // channel and leaves a timer behind.
    alertAudio: SilentAlertAudio(),
  );

  await services.sessionStore.save(sampleSession());

  await tester.pumpWidget(
    MaterialApp(
      home: AccidentHistoryScreen(
        services: services,
        driverId: testDriverId,
        tileProvider: OfflineTileProvider(),
      ),
    ),
  );
}

/// Pumps past the initial read without `pumpAndSettle`, which a spinner blocks.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  testWidgets('shows a spinner until the first read completes', (
    WidgetTester tester,
  ) async {
    final HistoryBackend backend = HistoryBackend()..gate = Completer<void>();
    backend.queueBody(
      accidentHistoryBody(
        accidents: <Map<String, dynamic>>[accidentHistoryRowJson()],
      ),
    );

    await pumpHistory(tester, backend);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    backend.gate!.complete();
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('lists every accident the backend returned', (
    WidgetTester tester,
  ) async {
    final HistoryBackend backend = HistoryBackend()
      ..queueBody(
        accidentHistoryBody(
          accidents: <Map<String, dynamic>>[
            accidentHistoryRowJson(id: 43),
            accidentHistoryRowJson(id: 42),
          ],
        ),
      );

    await pumpHistory(tester, backend);
    await settle(tester);

    expect(find.byType(AccidentHistoryCard), findsNWidgets(2));
    expect(find.text('2 accidents on record'), findsOneWidget);
    expect(find.text('Accident history'), findsOneWidget);
  });

  testWidgets('singular wording for a single accident', (
    WidgetTester tester,
  ) async {
    final HistoryBackend backend = HistoryBackend()
      ..queueBody(
        accidentHistoryBody(
          accidents: <Map<String, dynamic>>[accidentHistoryRowJson()],
        ),
      );

    await pumpHistory(tester, backend);
    await settle(tester);

    expect(find.text('1 accident on record'), findsOneWidget);
  });

  testWidgets('an empty history says so and offers a refresh', (
    WidgetTester tester,
  ) async {
    final HistoryBackend backend = HistoryBackend()
      ..queueBody(accidentHistoryBody(accidents: <Map<String, dynamic>>[]));

    await pumpHistory(tester, backend);
    await settle(tester);

    expect(find.text('No accident history found.'), findsOneWidget);
    expect(find.text('Refresh'), findsOneWidget);
    expect(find.byType(AccidentHistoryCard), findsNothing);
  });

  testWidgets('a failed first read shows the server message and a retry', (
    WidgetTester tester,
  ) async {
    final HistoryBackend backend = HistoryBackend()
      ..queueResponse(500, errorBody('Internal server error: boom'));

    await pumpHistory(tester, backend);
    await settle(tester);

    expect(find.text('Could not load your accident history'), findsOneWidget);
    expect(find.text('boom'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('a 403 offers sign-in advice, not a retry that cannot work', (
    WidgetTester tester,
  ) async {
    final HistoryBackend backend = HistoryBackend()
      ..queueResponse(
        403,
        errorBody('You can only act on your own driver account.'),
      );

    await pumpHistory(tester, backend);
    await settle(tester);

    expect(find.text('Your session has expired'), findsOneWidget);
    expect(find.text('Back to dashboard'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('the request names the session driver and carries the token', (
    WidgetTester tester,
  ) async {
    final HistoryBackend backend = HistoryBackend();

    await pumpHistory(tester, backend);
    await settle(tester);

    final http.Request request = backend.requests.single;
    expect(request.url.path, '/api/accident/history');
    expect(request.url.queryParameters['driverId'], '$testDriverId');
    expect(request.headers['Authorization'], startsWith('Bearer '));
  });

  testWidgets('the app-bar refresh asks the backend again', (
    WidgetTester tester,
  ) async {
    final HistoryBackend backend = HistoryBackend()
      ..queueBody(
        accidentHistoryBody(
          accidents: <Map<String, dynamic>>[accidentHistoryRowJson()],
        ),
      )
      ..queueBody(
        accidentHistoryBody(
          accidents: <Map<String, dynamic>>[accidentHistoryRowJson()],
        ),
      );

    await pumpHistory(tester, backend);
    await settle(tester);
    expect(backend.requests, hasLength(1));

    await tester.tap(find.byTooltip('Refresh history'));
    await settle(tester);

    expect(backend.requests, hasLength(2));
  });

  testWidgets('a failed refresh keeps the rows and says they are stale', (
    WidgetTester tester,
  ) async {
    final HistoryBackend backend = HistoryBackend()
      ..queueBody(
        accidentHistoryBody(
          accidents: <Map<String, dynamic>>[accidentHistoryRowJson()],
        ),
      )
      ..queueTransportFailure();

    await pumpHistory(tester, backend);
    await settle(tester);
    expect(find.byType(AccidentHistoryCard), findsOneWidget);

    await tester.tap(find.byTooltip('Refresh history'));
    await settle(tester);

    expect(find.byType(AccidentHistoryCard), findsOneWidget);
    expect(
      find.textContaining('Could not refresh'),
      findsOneWidget,
      reason: 'blanking a crash log on a network blip is the worse outcome',
    );
  });

  testWidgets('tapping a row opens the detail screen for that accident', (
    WidgetTester tester,
  ) async {
    final HistoryBackend backend = HistoryBackend()
      ..queueBody(
        accidentHistoryBody(
          accidents: <Map<String, dynamic>>[accidentHistoryRowJson(id: 42)],
        ),
      );

    await pumpHistory(tester, backend);
    await settle(tester);

    await tester.tap(find.byType(AccidentHistoryCard));
    await tester.pumpAndSettle();

    expect(find.byType(AccidentDetailScreen), findsOneWidget);
    expect(find.text('Accident #42'), findsOneWidget);
  });
}
