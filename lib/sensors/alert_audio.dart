/// The sounds the confirmation flow makes: an alarm tone and a spoken prompt.
///
/// An interface for the same reason `MotionSource` and `LocationSource` are:
/// audio is a platform channel, a widget test has no speaker, and the behaviour
/// worth asserting is *what was asked for and when it stopped* - not whether a
/// tone was audible. A fake can record that; a real device cannot be checked in
/// a test at all.
///
/// Every method is quiet about failure. A phone with no TTS engine, a volume at
/// zero, a lost audio focus or a platform channel that is simply not there are
/// conditions the driver cannot fix and must not be shown as errors during the
/// seconds after a crash. The response is carried by the screen and by the
/// backend's dispatch; the sound is an aid, and an aid that threw would take
/// down the screen it exists to help.
abstract class AlertAudio {
  /// Starts the alarm tone, repeating until [stop] is called.
  ///
  /// Starting while already playing is harmless: the caller may restart after
  /// an interruption without tracking playback state itself.
  Future<void> startAlarm();

  /// Speaks [text] once.
  ///
  /// Completes when the utterance has been accepted, not when it has finished -
  /// callers drive repetition themselves so the cadence stays visible and
  /// testable.
  Future<void> speak(String text);

  /// Stops the alarm and any speech immediately.
  ///
  /// Called on every exit from the confirmation flow: the driver's answer, the
  /// countdown expiring, the screen closing, and sign-out. Safe to call
  /// repeatedly, and safe when nothing is playing.
  Future<void> stop();

  /// Releases everything the implementation holds.
  Future<void> dispose();

  /// The heading shown by the confirmation flow.
  ///
  /// Short and capitalised on screen, because it is the one line a dazed driver
  /// has to read and act on.
  static const String prompt = 'Are you OK?';

  /// The sentence actually spoken aloud.
  ///
  /// Longer than [prompt] on purpose. On screen "Are you OK?" is a heading the
  /// eye takes in at once; spoken from inside a pocket, over an alarm, it is
  /// half a turn of phrase. The full sentence says what is wanted - a
  /// confirmation - rather than leaving a dazed listener to work out what the
  /// question is asking of them.
  static const String spokenPrompt = 'Are you OK? Please confirm your safety.';
}

/// An [AlertAudio] that makes no sound, and records what it was asked to do.
///
/// Used by every automated test, and it is also the app's safe mode: a
/// simulated impact uses it, so pressing a test button neither makes noise nor
/// exercises a plugin. It doubles as the honest fallback on a device with no
/// audio at all.
class SilentAlertAudio implements AlertAudio {
  /// How many times [startAlarm] has been called.
  int alarmStarts = 0;

  /// How many times [stop] has been called.
  int stops = 0;

  /// Whether the alarm is currently considered playing.
  bool get isAlarming => _isAlarming;
  bool _isAlarming = false;

  /// Every phrase spoken, in order.
  final List<String> spoken = <String>[];

  /// Whether [dispose] has been called.
  bool get isDisposed => _isDisposed;
  bool _isDisposed = false;

  @override
  Future<void> startAlarm() async {
    alarmStarts++;
    _isAlarming = true;
  }

  @override
  Future<void> speak(String text) async {
    spoken.add(text);
  }

  @override
  Future<void> stop() async {
    stops++;
    _isAlarming = false;
  }

  @override
  Future<void> dispose() async {
    _isDisposed = true;
    _isAlarming = false;
  }
}
