import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'alert_audio.dart';

/// The real [AlertAudio]: `flutter_tts` for the prompt, the platform alert
/// sound for the tone.
///
/// `flutter_tts` was already a dependency of this project - it is declared in
/// `pubspec.yaml` and imported by nothing, which is the clearest evidence that
/// the confirmation flow was started and not finished. This class is what makes
/// that dependency earn its place; no new package is added.
///
/// **The alarm is a platform alert sound, repeated on a timer, not a custom
/// tone.** Playing an arbitrary audio asset would need an audio-player package,
/// and a life-safety feature should not grow a dependency so that it can make a
/// noise. `SystemSound.play` reaches the device's own alert channel, which is
/// audible and obeys the user's volume and silent-switch settings - the correct
/// behaviour for an alarm that must not be louder than the driver asked for. It
/// is paired with a heavy haptic so the prompt is still felt if the phone is on
/// silent.
///
/// **Every platform call is bounded.** `flutter_tts` talks to a native engine
/// that can be absent, busy, mid-initialisation or wedged, and a
/// `MethodChannel` future for such an engine never completes. Two things follow,
/// and both are safety properties rather than polish:
///
/// * [stop] can never hold the caller. It cancels the alarm timer synchronously
///   and then *asks* the engine to be quiet; whether the engine answers is
///   recorded in [isSpeechStopConfirmed] instead of being awaited forever.
///   Emergency confirmation and cancellation call this on every exit from the
///   flow, so a hang here would freeze the screen that exists to get help.
/// * [speak] can never pile up. Each request takes a token, and a request that
///   finds it has been superseded stops before it reaches the engine - so two
///   utterances cannot overlap even when the first one is still blocked on a
///   silent engine.
///
/// The class never claims more than it knows: [isSpeechStopConfirmed] is true
/// only when the native engine actually answered the stop request. Silence the
/// engine did not confirm is reported as unconfirmed, not as stopped.
///
/// Every method swallows its own failures. A phone with no TTS engine, a lost
/// audio focus, a platform channel that is not wired up (which is what a widget
/// test hits) are conditions the driver cannot fix, and an exception here would
/// take down the screen that exists to ask whether they are hurt. See
/// [AlertAudio] for why the interface is quiet about failure.
class TtsAlertAudio implements AlertAudio {
  /// [alarmInterval] is the gap between alert tones while the alarm runs.
  ///
  /// 700 ms is fast enough to read as an alarm and slow enough that the tones
  /// do not merge into one continuous noise the driver would tune out.
  ///
  /// [engineTimeout] bounds *every* call into the native speech engine. It is
  /// short on purpose: the spoken prompt is an aid to a question that is already
  /// on screen, so waiting more than a second for the engine to accept it buys
  /// nothing. Injecting it keeps the tests fast.
  ///
  /// [tts] is injectable so the speech layer can be substituted without a
  /// platform channel; production builds its own.
  TtsAlertAudio({
    Duration? alarmInterval,
    Duration? engineTimeout,
    FlutterTts? tts,
    bool configureEngine = true,
  }) : _alarmInterval = alarmInterval ?? const Duration(milliseconds: 700),
       _engineTimeout = engineTimeout ?? defaultEngineTimeout,
       _tts = tts ?? FlutterTts(),
       _shouldConfigureEngine = configureEngine;

  /// How long any one native engine call may take before it is abandoned.
  ///
  /// 1.5 s: long enough for a healthy engine to accept a short utterance, short
  /// enough that a wedged one is invisible to the driver.
  static const Duration defaultEngineTimeout = Duration(milliseconds: 1500);

  final Duration _alarmInterval;
  final Duration _engineTimeout;
  final FlutterTts _tts;
  final bool _shouldConfigureEngine;

  Timer? _alarmTimer;

  bool _isConfigured = false;
  bool _isDisposed = false;

  /// Bumped on every [speak] and every [stop].
  ///
  /// A speak request carries the token it started with; when the token has moved
  /// on by the time the engine is free, the request is dropped rather than
  /// spoken. That is what stops two utterances overlapping when the first is
  /// still blocked, and what stops a prompt being spoken *after* the driver has
  /// answered and the flow has asked for silence.
  int _speechToken = 0;

  bool _isSpeechStopConfirmed = false;

  /// Whether the native engine confirmed it stopped speaking.
  ///
  /// False before a stop, and false after one the engine did not answer -
  /// because "we asked" and "it stopped" are not the same claim, and this class
  /// must not make the stronger one. Consulted by the tests that pin the
  /// timeout behaviour down; nothing in the app acts on it, because there is
  /// nothing the app could do differently if it were false.
  bool get isSpeechStopConfirmed => _isSpeechStopConfirmed;

  @override
  Future<void> startAlarm() async {
    if (_isDisposed || _alarmTimer != null) {
      // Already running. Restarting is documented as harmless, and returning
      // rather than stacking a second timer is what keeps it harmless.
      return;
    }

    await _playAlarmTick();

    if (_isDisposed || _alarmTimer != null) {
      return;
    }

    _alarmTimer = Timer.periodic(_alarmInterval, (_) => _playAlarmTick());
  }

  @override
  Future<void> speak(String text) async {
    if (_isDisposed) {
      return;
    }

    final int token = ++_speechToken;

    // Configuring first, because an unconfigured engine speaks at a default
    // rate a dazed driver may not follow. Every step is bounded, so a wedge in
    // configuration cannot become a wedge in speech.
    await _configureEngineOnce();

    if (token != _speechToken || _isDisposed) {
      return;
    }

    // Stopping first is what prevents overlapping speech: whatever the engine
    // was saying, the newer prompt replaces it rather than talking over it.
    await _askEngine(_tts.stop);

    if (token != _speechToken || _isDisposed) {
      return;
    }

    await _askEngine(() => _tts.speak(text));
  }

  @override
  Future<void> stop() async {
    // Cancelled first and synchronously: this is the part that actually stops
    // the alarm, and it must happen before anything that can block.
    _alarmTimer?.cancel();
    _alarmTimer = null;

    // Supersedes any speak request that has not yet reached the engine, so a
    // prompt cannot start playing after the driver has already answered.
    _speechToken++;

    // Deliberately not awaited by the caller. The engine is asked to be quiet
    // and the answer (or its absence) is recorded; the future returned here
    // completes immediately, so sign-out, screen disposal and the driver's
    // answer never wait on a silent plugin. See [_askEngine] for the bound.
    unawaited(_stopSpeech());
  }

  /// Asks the engine to stop and records whether it confirmed.
  Future<void> _stopSpeech() async {
    final bool confirmed = await _askEngine(_tts.stop);
    _isSpeechStopConfirmed = confirmed;
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) {
      return;
    }

    _isDisposed = true;
    _alarmTimer?.cancel();
    _alarmTimer = null;
    _speechToken++;

    // Bounded, so disposal always completes - but still awaited here, because
    // this is the one place a real attempt at silencing the engine is worth
    // making on the way out.
    await _stopSpeech();
  }

  /// One alert tone plus a haptic, ignoring whatever the platform says.
  Future<void> _playAlarmTick() async {
    if (_isDisposed) {
      return;
    }

    await _askEngine(() => SystemSound.play(SystemSoundType.alert));
    await _askEngine(HapticFeedback.heavyImpact);
  }

  /// Sets the engine's language and rate the first time it is needed.
  ///
  /// Deferred rather than done in the constructor so constructing this class
  /// costs nothing and cannot fail - a screen can create it before it knows
  /// whether the prompt will ever need to be spoken.
  Future<void> _configureEngineOnce() async {
    if (_isConfigured || !_shouldConfigureEngine) {
      return;
    }

    _isConfigured = true;

    await _askEngine(() => _tts.setLanguage('en-US'));
    // Slightly slower than default: this sentence is heard once, by someone
    // who may be dazed, over an alarm.
    await _askEngine(() => _tts.setSpeechRate(0.45));
    await _askEngine(() => _tts.setVolume(1));
    await _askEngine(() => _tts.awaitSpeakCompletion(true));
  }

  /// Runs one platform call, bounded in time and quiet about failure.
  ///
  /// Returns true when the call completed and false when it threw or ran past
  /// [_engineTimeout]. The boolean is the only honest signal available about a
  /// native engine: a timed-out call may still be running inside the plugin, so
  /// false means "unconfirmed", never "definitely did not happen".
  Future<bool> _askEngine(Future<Object?> Function() call) async {
    try {
      await call().timeout(_engineTimeout);
      return true;
    } catch (_) {
      // No TTS engine, a busy audio session, no platform channel (which is what
      // a widget test hits), or an engine that never answered. None of these is
      // actionable by the driver and none may take the screen down.
      return false;
    }
  }
}
