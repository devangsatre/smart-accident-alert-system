import 'dart:async';

import 'package:geolocator/geolocator.dart' as geo;

import '../models/location_sample.dart';
import '../models/location_status.dart';
import '../utils/app_config.dart';
import 'location_source.dart';

/// The real [LocationSource]: `geolocator` behind the app's own types.
///
/// This is the only file in the app that imports `geolocator`. Everything
/// above it deals in [LocationSample] and [LocationStatus], so swapping the
/// plugin - or replacing it with a fake in a test - touches nothing else.
///
/// Every platform concept is translated here once:
///
/// * `Position` becomes [LocationSample], with the plugin's `hasX` flags
///   deciding null-versus-zero. The plugin reports `0.0` for a value it could
///   not measure, and [LocationSample] deliberately distinguishes "stationary"
///   from "unknown" - the false-accident speed check depends on that
///   distinction, so the conversion has to preserve it.
/// * The plugin reports speed in metres per second; the backend and the
///   accident logic work in km/h, so it is converted here and nowhere else.
/// * Every failure becomes either a [LocationStatus] (a permission or service
///   problem is an answer the UI acts on) or a [LocationUnavailableException].
class GeolocatorLocationSource implements LocationSource {
  /// Creates the adapter.
  ///
  /// [fixTimeout] caps a single fix. It exists as a parameter because taking a
  /// fix is the one operation that can effectively hang (a cold GPS indoors),
  /// and the accident/alert paths that consume this must not hang with it.
  /// Defaults to [AppConfig.locationFixTimeout].
  GeolocatorLocationSource({Duration? fixTimeout})
    : _fixTimeout = fixTimeout ?? AppConfig.locationFixTimeout;

  final Duration _fixTimeout;

  /// Metres per second in one kilometre per hour.
  ///
  /// Named rather than inlined so the conversion below reads as a sentence.
  static const double _metresPerSecondPerKmh = 1000 / 3600;

  @override
  Future<LocationStatus> checkStatus() async {
    // Service before permission, deliberately: with the GPS toggle off the
    // plugin can report a permission that is technically still granted, and
    // "your permission is fine but location is switched off" needs different
    // instructions from "you refused permission".
    if (!await geo.Geolocator.isLocationServiceEnabled()) {
      return LocationStatus.serviceDisabled;
    }

    return _statusFrom(await geo.Geolocator.checkPermission());
  }

  @override
  Future<LocationStatus> requestPermission() async {
    if (!await geo.Geolocator.isLocationServiceEnabled()) {
      return LocationStatus.serviceDisabled;
    }

    try {
      return _statusFrom(await geo.Geolocator.requestPermission());
    } on geo.PermissionDefinitionsNotFoundException {
      // The manifest (Android) or Info.plist (iOS) is missing the location
      // declaration. That is a packaging bug, not something the driver can
      // act on, so it degrades to a plain denial rather than crashing. The
      // real cause is visible in the platform logs.
      return LocationStatus.denied;
    } on geo.PermissionRequestInProgressException {
      // A prompt was requested while the previous one was still on screen.
      // Reporting "not granted yet" keeps the driver on the screen with a
      // retry instead of surfacing a plugin-specific error.
      return LocationStatus.denied;
    }
  }

  @override
  Future<LocationSample> getCurrentPosition() async {
    final geo.Position position;

    try {
      position = await geo.Geolocator.getCurrentPosition(
        locationSettings: geo.LocationSettings(
          accuracy: geo.LocationAccuracy.high,
          timeLimit: _fixTimeout,
        ),
      );
    } on geo.LocationServiceDisabledException {
      // GPS was switched off between the status check and the fix.
      throw const LocationUnavailableException(
        'Location services were switched off before a fix could be taken.',
      );
    } on geo.PermissionDeniedException {
      throw const LocationUnavailableException(
        'Location permission was refused before a fix could be taken.',
      );
    } on geo.InvalidPermissionException {
      // The permission value the platform returned is not one the plugin
      // understands. Nothing the driver can do, so it folds into the generic
      // case rather than being reported as if the driver refused something.
      throw const LocationUnavailableException(
        'This device could not produce a location fix.',
      );
    } on TimeoutException {
      // `geolocator` enforces `LocationSettings.timeLimit` by throwing
      // `dart:async`'s own [TimeoutException] - it has no exception type of
      // its own for this, which is why the catch names the core class.
      throw const LocationUnavailableException(
        'No GPS fix arrived in time. Try again somewhere with a clearer view '
        'of the sky.',
      );
    } on Exception {
      // The remaining plugin failures - a platform channel that is not there,
      // a position update that could not be delivered, and anything the
      // plugin adds later. None are actionable by the driver, so they fold
      // into the one message that is. Catching broadly is deliberate here:
      // the alternative is a crash on an unanticipated plugin error, which on
      // a safety app is worse than an imprecise explanation.
      throw const LocationUnavailableException(
        'This device could not produce a location fix.',
      );
    }

    return _sampleFrom(position);
  }

  @override
  Future<bool> openAppSettings() => geo.Geolocator.openAppSettings();

  /// Maps the plugin's permission values onto the app's [LocationStatus].
  ///
  /// `whileInUse` and `always` are deliberately collapsed into [granted]:
  /// this app has no background tracking, so the weaker grant is the one it
  /// needs and the difference is not worth a state the UI would have to word.
  static LocationStatus _statusFrom(geo.LocationPermission permission) {
    return switch (permission) {
      geo.LocationPermission.always ||
      geo.LocationPermission.whileInUse => LocationStatus.granted,
      geo.LocationPermission.deniedForever => LocationStatus.deniedForever,
      // `denied` and anything the plugin reports that this app does not
      // recognise (`unableToDetermine`). Asking again is harmless, so the
      // retry path is the safe default.
      _ => LocationStatus.denied,
    };
  }

  /// Converts one plugin fix into the app's own type.
  static LocationSample _sampleFrom(geo.Position position) {
    return LocationSample(
      latitude: position.latitude,
      longitude: position.longitude,
      capturedAt: position.timestamp.toLocal(),
      // The `hasX` flags are what preserve "not measured" versus "zero"; see
      // the class comment. Without them a device that cannot report accuracy
      // would be indistinguishable from one reporting perfect accuracy.
      accuracyMeters: position.hasAccuracy ? position.accuracy : null,
      altitudeMeters: position.hasAltitude ? position.altitude : null,
      // Metres per second to km/h: the one place this conversion happens.
      speedKmh: position.hasSpeed
          ? position.speed / _metresPerSecondPerKmh
          : null,
      headingDegrees: position.hasHeading ? position.heading : null,
    );
  }
}
