import '../models/location_sample.dart';
import '../models/location_status.dart';

/// The device's ability to tell the app where it is.
///
/// An interface rather than a direct `geolocator` call for two reasons. It
/// keeps the plugin behind exactly one implementation file, so the rest of the
/// app never imports `geolocator` and never sees a `Position` - the same
/// boundary [LocationSample] was created for. And it lets a test drive every
/// branch the location screen has (granted, denied, permanently denied,
/// services off, no fix) without a platform channel, which is the only way
/// those branches can be tested at all: a widget test has no GPS.
///
/// Implementations must translate their platform's own vocabulary into
/// [LocationStatus], so callers only ever reason about the app's five states.
abstract class LocationSource {
  /// Reports whether a fix can be obtained right now, without prompting.
  ///
  /// Safe to call on screen entry: it may surface a system dialog only if the
  /// platform decides a previously-granted permission needs re-confirming.
  Future<LocationStatus> checkStatus();

  /// Asks the driver for permission, showing the OS prompt when the platform
  /// is willing to show one.
  ///
  /// Returns [LocationStatus.deniedForever] when the platform has decided not
  /// to ask again.
  Future<LocationStatus> requestPermission();

  /// Takes one GPS fix at the moment of the call.
  ///
  /// Throws [LocationUnavailableException] when permission is granted and
  /// services are on but no fix arrives in time; a fix that cannot be taken
  /// is a normal outdoor-indoor problem, not a programming error, so it is a
  /// typed exception the UI handles rather than an unhandled platform error.
  Future<LocationSample> getCurrentPosition();

  /// Opens this app's page in the OS settings, where a permanently denied
  /// permission can be re-granted.
  ///
  /// Returns false when the platform refused to open it.
  Future<bool> openAppSettings();
}

/// Raised when a fix was expected but could not be obtained.
///
/// Only [LocationStatus.unavailable] results in this: permission problems are
/// reported as a [LocationStatus] instead, because they are answers rather
/// than failures and the caller has to act on them differently.
class LocationUnavailableException implements Exception {
  const LocationUnavailableException(this.message);

  /// Plain-language reason, safe to show to the driver.
  final String message;

  @override
  String toString() => 'LocationUnavailableException($message)';
}
