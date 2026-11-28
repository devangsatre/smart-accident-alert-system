import '../models/location_sample.dart';
import '../models/location_status.dart';
import '../sensors/location_source.dart';

/// Everything the app does about knowing where the driver is.
///
/// Thin by design. It sequences the three steps that always happen together
/// (can we locate? does the driver need to grant anything? take a fix) and
/// remembers the last good fix, so callers do not each re-implement the
/// ordering. The actual device work is [LocationSource]'s, which keeps the
/// plugin out of this layer and makes every branch testable with a fake.
///
/// [latestFix] is the reason this class exists rather than the screen calling
/// the source directly: accident reporting needs the coordinates captured
/// around the impact, and by then the screen may already be gone. Holding the
/// last fix here means the alert path can attach coordinates it did not have
/// to fetch - which matters, because with a broken phone a fresh GPS fix is
/// exactly what is least likely to succeed.
///
/// Deliberately does **not** upload anything to the backend. The backend has
/// a `POST /api/location/update` endpoint, but nothing in this milestone
/// needs a server-side breadcrumb trail, and posting the driver's live
/// position every few seconds is a privacy decision that should be taken
/// deliberately rather than as a side effect of showing the screen.
class LocationService {
  /// [source] is the device-facing implementation; tests pass a fake.
  LocationService({required this.source});

  /// The device-facing implementation.
  ///
  /// Public to match the rest of the services (`EmergencyContactService`
  /// exposes its `apiClient` the same way), and because a screen that needs to
  /// open the OS settings page reaches it through here.
  final LocationSource source;

  LocationSample? _latestFix;

  /// The most recent successful fix, or null before the first one.
  ///
  /// Cached rather than returned-to-caller so an accident detected later can
  /// still name a location.
  LocationSample? get latestFix => _latestFix;

  /// Whether a fix has been taken at all.
  bool get hasFix => _latestFix != null;

  /// Reports whether a fix can be obtained, without prompting.
  Future<LocationStatus> checkStatus() => source.checkStatus();

  /// Asks for permission, showing the OS prompt when the platform will.
  Future<LocationStatus> requestPermission() => source.requestPermission();

  /// Takes one fix and caches it as [latestFix].
  ///
  /// Throws [LocationUnavailableException] when a fix could not be taken; a
  /// successful fix is the only thing that updates the cache, so a failed
  /// attempt never replaces a good older fix with nothing.
  Future<LocationSample> takeFix() async {
    final LocationSample fix = await source.getCurrentPosition();
    _latestFix = fix;
    return fix;
  }

  /// Opens this app's OS settings page, for re-granting a permission the
  /// platform will no longer prompt for.
  Future<bool> openAppSettings() => source.openAppSettings();

  /// Forgets the cached fix.
  ///
  /// Called on sign-out: the last known position belongs to the session that
  /// took it, and carrying it into the next one would show the previous
  /// driver's whereabouts. Safe to call when nothing is cached.
  void clear() => _latestFix = null;
}
