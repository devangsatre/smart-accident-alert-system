import 'package:accident_alert_app/models/location_sample.dart';
import 'package:accident_alert_app/models/location_status.dart';
import 'package:accident_alert_app/sensors/location_source.dart';

/// A [LocationSource] a test can drive by hand.
///
/// Exists because GPS cannot be exercised in a widget test and should not be
/// reached from a unit test. Every field is settable from the test, so each of
/// the screen's branches - granted, denied, permanently denied, services off,
/// no fix - is reproducible without a platform channel.
///
/// The counters are the point of the fake rather than a convenience: several
/// of the behaviours worth asserting are about *how many times* something was
/// asked for (a retry must re-request; a fix must not be taken when permission
/// is blocked), and those are only visible if the fake records them.
class FakeLocationSource implements LocationSource {
  /// What [checkStatus] and [requestPermission] return.
  ///
  /// One field for both because most tests care about the state, not which
  /// method produced it.
  LocationStatus status = LocationStatus.granted;

  /// The fix [getCurrentPosition] returns when [fixError] is null.
  LocationSample fix = sampleLocationSample();

  /// When set, [getCurrentPosition] throws this instead of returning [fix].
  LocationUnavailableException? fixError;

  /// How many times [checkStatus] was called.
  int checkStatusCalls = 0;

  /// How many times [requestPermission] was called.
  int requestPermissionCalls = 0;

  /// How many times [getCurrentPosition] was called.
  int fixCalls = 0;

  /// How many times [openAppSettings] was called.
  int openAppSettingsCalls = 0;

  @override
  Future<LocationStatus> checkStatus() async {
    checkStatusCalls++;
    return status;
  }

  @override
  Future<LocationStatus> requestPermission() async {
    requestPermissionCalls++;
    return status;
  }

  @override
  Future<LocationSample> getCurrentPosition() async {
    fixCalls++;
    final LocationUnavailableException? error = fixError;
    if (error != null) {
      throw error;
    }
    return fix;
  }

  @override
  Future<bool> openAppSettings() async {
    openAppSettingsCalls++;
    return true;
  }
}

/// A fix matching the coordinates the backend documentation uses, so test
/// output lines up with the examples in `LocationController`.
LocationSample sampleLocationSample({
  double latitude = 19.8762,
  double longitude = 75.3433,
  double? accuracyMeters = 5,
  double? speedKmh = 45.5,
  DateTime? capturedAt,
}) {
  return LocationSample(
    latitude: latitude,
    longitude: longitude,
    capturedAt: capturedAt ?? DateTime(2026, 9, 19, 17, 4, 32),
    accuracyMeters: accuracyMeters,
    altitudeMeters: 563,
    speedKmh: speedKmh,
    headingDegrees: 180,
  );
}
