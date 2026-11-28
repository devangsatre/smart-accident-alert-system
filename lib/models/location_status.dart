/// Why the device can, or cannot, currently produce a GPS fix.
///
/// The app's own vocabulary, mapped from the `geolocator` plugin's permission
/// and exception surface by the adapter in
/// `lib/sensors/geolocator_location_source.dart`. Screens and tests use this
/// enum instead of the plugin's types, for the same reason
/// [LocationSample] exists: it keeps the plugin behind one file and lets a
/// test describe a device state without a platform channel.
///
/// One enum rather than a permission enum plus a service enum, because the
/// UI only ever asks one question - "can I show coordinates, and if not, what
/// should the driver do about it?" - and a combined value answers it directly.
enum LocationStatus {
  /// Permission granted and the device's location services are switched on.
  /// A fix should be obtainable; if one still cannot be produced the service
  /// reports [unavailable] rather than this.
  granted,

  /// The driver refused the permission prompt this time. Asking again is
  /// allowed, and on Android will show the prompt again.
  denied,

  /// The driver refused permanently, so the platform will no longer show a
  /// prompt. Only the OS settings page for this app can undo it.
  deniedForever,

  /// Permission is not the problem: the device's own location services
  /// (the GPS toggle) are switched off.
  serviceDisabled,

  /// Permission is granted and services are on, but no fix could be obtained
  /// within the allowed time - typically indoors, or between satellites.
  /// Retrying later usually succeeds, so this is worth a retry button.
  unavailable,
}

/// Extension so call sites read as `status.isPermissionProblem` rather than
/// a top-level function, which keeps the switch sites uncluttered.
extension LocationStatusX on LocationStatus {
  /// True when granting the permission would let the app proceed.
  ///
  /// Distinct from [LocationStatus.serviceDisabled], where the driver has to
  /// change a device-wide setting instead. The location screen words its
  /// guidance differently for the two, so the distinction is worth naming.
  bool get isPermissionProblem =>
      this == LocationStatus.denied || this == LocationStatus.deniedForever;

  /// True when the status means "the app cannot show coordinates right now",
  /// whichever of the several reasons applies.
  bool get isBlocked => this != LocationStatus.granted;
}
