/// One GPS fix: where the device was, and how trustworthy that reading is.
///
/// This is the app's own shape rather than `geolocator`'s `Position`, for the
/// same reason [EmergencyContact] is not the backend entity: it keeps the
/// plugin behind a single service, lets a test build a fix by hand with no
/// platform channel, and gives the accident-detection work one stable type to
/// reason about.
///
/// Units are fixed here because the backend expects specific ones: [speedKmh]
/// in km/h (`LocationUpdateRequest.speedKmh`) even though the platform reports
/// metres per second, so the conversion happens once, in the geolocator
/// adapter, rather than at every use.
class LocationSample {
  const LocationSample({
    required this.latitude,
    required this.longitude,
    required this.capturedAt,
    this.accuracyMeters,
    this.altitudeMeters,
    this.speedKmh,
    this.headingDegrees,
  });

  /// Degrees north of the equator, -90 to 90.
  final double latitude;

  /// Degrees east of the prime meridian, -180 to 180.
  final double longitude;

  /// When the platform took the reading.
  final DateTime capturedAt;

  /// Radius of uncertainty in metres, or null when the platform reported none.
  ///
  /// A large value means the coordinates should not be trusted closely.
  final double? accuracyMeters;

  /// Metres above sea level, when reported.
  final double? altitudeMeters;

  /// Ground speed in km/h, when the platform could derive it.
  ///
  /// Null rather than zero when unknown: "not moving" and "we could not tell"
  /// are different facts, and the false-accident checks must not read a
  /// missing speed as a stationary vehicle.
  final double? speedKmh;

  /// Direction of travel in degrees from true north, when reported.
  final double? headingDegrees;

  /// Whether the accuracy radius is poor enough that the fix is barely useful.
  ///
  /// 100 m is the threshold: at that point the app still knows which street
  /// the driver is on, but not where on it.
  bool get isLowAccuracy {
    final double? accuracy = accuracyMeters;
    return accuracy != null && accuracy > lowAccuracyThresholdMeters;
  }

  /// Accuracy radius above which a fix is reported as unreliable.
  static const double lowAccuracyThresholdMeters = 100;

  /// The coordinates grouped for reading: `19.876200, 75.343300`.
  String get formattedCoordinates =>
      '${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}';

  /// A Google Maps link for these coordinates.
  ///
  /// The backend builds the same link for alert messages
  /// (`LocationService.buildGoogleMapsLink`); this copy lets the driver see
  /// where the app thinks they are without a server round trip.
  String get mapsUrl => 'https://maps.google.com/?q=$latitude,$longitude';
}
