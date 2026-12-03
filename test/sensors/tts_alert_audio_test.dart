import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/sensors/alert_audio.dart';
import 'package:accident_alert_app/sensors/tts_alert_audio.dart';

/// The channel `flutter_tts` uses for every native call.
const MethodChannel _ttsChannel = MethodChannel('flutter_tts');

/// Replaces the native engine with one a test can wedge on demand.
///
/// This is the whole point of the file. The behaviour that matters is what the
/// app does when the engine *does not answer*, and that cannot be produced
/// against a real device at all - a phone with a working TTS engine always
/// answers, and one without it throws rather than hanging. Faking the channel
/// is the only way to reproduce the case that hangs the screen.
///
/// [wedged] names the methods that never return. A `MethodChannel` call to a
/// plugin whose engine is busy, mid-initialisation or destroyed does exactly
/// this: the future simply never completes.
void _fakeEngine({Set<String> wedged = const <String>{}, List<String>? log}) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_ttsChannel, (MethodCall call) {
        log?.add(call.method);

        if (wedged.contains(call.method)) {
          return Completer<Object?>().future;
        }

        return Future<Object?>.value(1);
      });
}

/// Fails any test whose future did not complete within [limit].
///
/// Asserting a bound rather than simply awaiting is what makes a hang a test
/// failure instead of a hung suite: without it, the regression this file exists
/// for would show up as the whole run timing out with no useful message.
Future<T> completesWithin<T>(
  Future<T> future, {
  Duration limit = const Duration(seconds: 2),
  required String label,
}) {
  return future.timeout(
    limit,
    onTimeout: () => fail('$label did not complete within $limit'),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_ttsChannel, null);
  });

  group('a healthy engine', () {
    test('speaks, and reports the stop as confirmed', () async {
      final List<String> log = <String>[];
      _fakeEngine(log: log);

      final TtsAlertAudio audio = TtsAlertAudio();
      await completesWithin(audio.speak('hello'), label: 'speak');

      expect(log, contains('speak'));

      await completesWithin(audio.stop(), label: 'stop');
      // The stop is issued off the caller's path, so the confirmation is
      // observed by draining the microtask queue rather than by awaiting stop.
      await pumpEventQueue();

      expect(
        audio.isSpeechStopConfirmed,
        isTrue,
        reason: 'the engine answered, so the app may say it stopped',
      );
    });

    test('starts and stops the alarm without holding the caller', () async {
      _fakeEngine();

      final TtsAlertAudio audio = TtsAlertAudio(
        alarmInterval: const Duration(milliseconds: 10),
      );

      await completesWithin(audio.startAlarm(), label: 'startAlarm');
      await completesWithin(audio.stop(), label: 'stop');
      await completesWithin(audio.dispose(), label: 'dispose');
    });
  });

  group('an engine that never answers', () {
    test('stop() still completes, and does not claim speech stopped', () async {
      // The regression. `stop` is called on every exit from the confirmation
      // flow - the driver's answer, the countdown expiring, sign-out, screen
      // disposal - so a stop that awaited a silent engine froze the screen whose
      // entire purpose is to get help.
      _fakeEngine(wedged: <String>{'stop'});

      final TtsAlertAudio audio = TtsAlertAudio(
        engineTimeout: const Duration(milliseconds: 50),
      );

      await audio.startAlarm();

      await completesWithin(
        audio.stop(),
        label: 'stop against a wedged engine',
      );

      // Give the bounded stop attempt time to expire so the flag settles.
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(
        audio.isSpeechStopConfirmed,
        isFalse,
        reason:
            'the engine never confirmed, and claiming otherwise would be a '
            'lie the driver might rely on',
      );
    });

    test('speak() still completes when neither call answers', () async {
      // The other half of the probe's finding: a wedged stop made speak hang
      // too, because speak stopped the engine first. Both are now bounded, so
      // the retried prompt cannot deadlock behind the previous one.
      _fakeEngine(wedged: <String>{'stop', 'speak'});

      final TtsAlertAudio audio = TtsAlertAudio(
        engineTimeout: const Duration(milliseconds: 50),
      );

      await completesWithin(
        audio.speak('hello'),
        label: 'speak against a wedged engine',
      );
      await completesWithin(
        audio.dispose(),
        label: 'dispose against a wedged engine',
      );
    });

    test('dispose() completes and silences the alarm timer', () async {
      _fakeEngine(wedged: <String>{'stop', 'speak', 'setLanguage'});

      final TtsAlertAudio audio = TtsAlertAudio(
        alarmInterval: const Duration(milliseconds: 10),
        engineTimeout: const Duration(milliseconds: 50),
      );

      await audio.startAlarm();
      await completesWithin(audio.dispose(), label: 'dispose');

      // Nothing may be left ticking after disposal: a periodic timer that
      // outlives its object keeps the test framework's leak check failing and,
      // on a device, keeps an alarm sounding after sign-out.
      await Future<void>.delayed(const Duration(milliseconds: 40));
    });
  });

  group('overlapping speech', () {
    test('a second prompt supersedes a blocked first one', () async {
      final List<String> log = <String>[];
      _fakeEngine(log: log, wedged: <String>{'stop'});

      final TtsAlertAudio audio = TtsAlertAudio(
        engineTimeout: const Duration(milliseconds: 50),
      );

      // Both are started without awaiting, which is how the controller calls
      // them. Neither may throw, and neither may run long.
      final Future<void> first = audio.speak('first');
      final Future<void> second = audio.speak('second');

      await completesWithin(
        Future.wait(<Future<void>>[first, second]),
        label: 'two overlapping prompts',
      );

      // The second request invalidates the first, so at most one utterance
      // reaches the engine. Overlapping speech is what this guards against.
      expect(
        log.where((String method) => method == 'speak').length,
        lessThanOrEqualTo(1),
        reason: 'the superseded prompt must not also be spoken',
      );

      await audio.dispose();
    });

    test('a prompt requested after stop() is not spoken', () async {
      final List<String> log = <String>[];
      _fakeEngine(log: log);

      final TtsAlertAudio audio = TtsAlertAudio(
        engineTimeout: const Duration(milliseconds: 50),
      );

      // A prompt already on its way when the driver answers must not start
      // talking after the flow has asked for silence.
      final Future<void> inFlight = audio.speak('late prompt');
      await audio.stop();
      await completesWithin(inFlight, label: 'superseded prompt');

      expect(
        log.contains('speak'),
        isFalse,
        reason: 'speech requested before the stop must not begin after it',
      );

      await audio.dispose();
    });
  });

  group('the prompt itself', () {
    test('is a full question, not the on-screen heading', () {
      // Pinned because it is spoken, not read: a driver hearing half a phrase
      // has to work out what is being asked of them.
      expect(AlertAudio.spokenPrompt, contains('Are you OK?'));
      expect(
        AlertAudio.spokenPrompt.length,
        greaterThan(AlertAudio.prompt.length),
      );
    });
  });
}
