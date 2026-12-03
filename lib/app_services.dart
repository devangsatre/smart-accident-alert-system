import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'controllers/accident_confirmation_controller.dart';
import 'sensors/alert_audio.dart';
import 'sensors/geolocator_location_source.dart';
import 'sensors/location_source.dart';
import 'sensors/motion_source.dart';
import 'sensors/sensors_plus_motion_source.dart';
import 'sensors/tts_alert_audio.dart';
import 'services/accident_alert_service.dart';
import 'services/accident_delivery_service.dart';
import 'services/accident_detection_service.dart';
import 'services/accident_history_service.dart';
import 'services/accident_response_service.dart';
import 'services/api_client.dart';
import 'services/auth_service.dart';
import 'services/confirmed_accident_trigger.dart';
import 'services/driver_profile_service.dart';
import 'services/emergency_contact_service.dart';
import 'services/location_service.dart';
import 'storage/device_id_provider.dart';
import 'storage/session_store.dart';

/// The app's long-lived objects, built once and handed down to the screens.
///
/// This is deliberately a plain constructor-initialised class rather than a
/// service locator, an InheritedWidget or a DI package: with a handful of
/// objects and a handful of screens, passing them explicitly is less machinery
/// than any alternative, and it keeps the screens testable - a test builds its
/// own [AppServices] with fakes instead of reaching for global state.
///
/// Wiring lives here so the widgets never construct their own storage or HTTP
/// client, which is what would make them hard to test.
class AppServices {
  /// Every collaborator can be overridden, which is how tests supply an
  /// in-memory secure storage and a mock HTTP client.
  AppServices({
    FlutterSecureStorage? secureStorage,
    http.Client? httpClient,
    String? baseUrl,
    DeviceIdProvider? deviceIdProvider,
    LocationSource? locationSource,
    MotionSource? motionSource,
    AccidentDetectionService? accidentDetectionService,
    AccidentAlertService? accidentAlertService,
    AccidentDeliveryService? accidentDeliveryService,
    AccidentResponseService? accidentResponseService,
    ConfirmedAccidentTrigger? confirmedAccidentTrigger,
    AlertAudio? alertAudio,
  }) {
    final FlutterSecureStorage storage =
        secureStorage ?? const FlutterSecureStorage();

    // `deviceIdProvider` is overridable because a failing one is the only way
    // to exercise the splash screen's retry path; the storage it hides behind
    // cannot be made to throw through the mock.
    this.deviceIdProvider =
        deviceIdProvider ?? DeviceIdProvider(storage: storage);
    sessionStore = SessionStore(storage: storage);
    apiClient = ApiClient(
      sessionStore: sessionStore,
      httpClient: httpClient,
      baseUrl: baseUrl,
    );
    authService = AuthService(apiClient: apiClient, sessionStore: sessionStore);
    emergencyContactService = EmergencyContactService(apiClient: apiClient);

    // The signed-in driver's own profile. Built from the same HTTP client as
    // every other call, and reachable only through `/api/driver/me` - the
    // backend derives the driver id from the token, so this service has no
    // driver id to pass and none it could get wrong (ANALYSIS.md F5).
    driverProfileService = DriverProfileService(apiClient: apiClient);

    // The report path, built from the same HTTP client as every other backend
    // call. Kept separate from the detection service on purpose - the detector
    // has no client at all, so it cannot send even by mistake.
    this.accidentAlertService =
        accidentAlertService ?? AccidentAlertService(apiClient: apiClient);

    // The read side of the same accident: what the backend actually delivered.
    // A separate service from the report path on purpose - this one is a plain
    // GET that may be repeated, and it must never be mistaken for the one-shot
    // send.
    this.accidentDeliveryService =
        accidentDeliveryService ??
        AccidentDeliveryService(apiClient: apiClient);

    // The driver's past accidents. A third read-only service, separate from the
    // delivery one because they answer different questions about different
    // things: that one is "who was told about this crash", this one is "which
    // crashes have there been".
    accidentHistoryService = AccidentHistoryService(apiClient: apiClient);

    // Overridable for the same reason `deviceIdProvider` is: GPS cannot be
    // exercised in a widget test, so every screen test supplies a fake.
    // Production builds the geolocator-backed source here and nowhere else.
    this.locationSource = locationSource ?? GeolocatorLocationSource();
    locationService = LocationService(source: this.locationSource);

    // Motion sensors, behind the same kind of adapter as location and for the
    // same reason: a widget test has no accelerometer, so the monitoring
    // screen's tests inject a fake rather than reaching a platform channel.
    this.motionSource = motionSource ?? const SensorsPlusMotionSource();
    this.accidentDetectionService =
        accidentDetectionService ??
        AccidentDetectionService(
          motionSource: this.motionSource,
          locationService: locationService,
        );

    // The confirmed-accident decision watches the detection service, so it is
    // built from whatever that resolved to - injected or default. It sends
    // nothing itself; it only says when an impact is worth offering to report.
    this.confirmedAccidentTrigger =
        confirmedAccidentTrigger ??
        ConfirmedAccidentTrigger(detection: this.accidentDetectionService);

    // Answers a prompt the server is already holding. Separate from the report
    // path because the two have different rules: a report is sent at most once
    // ever, an answer may be sent for an accident that already exists.
    this.accidentResponseService =
        accidentResponseService ??
        AccidentResponseService(apiClient: apiClient);

    // The alarm and the spoken prompt. Overridable so every widget test runs
    // against `SilentAlertAudio` and no test ever touches a platform channel.
    this.alertAudio = alertAudio ?? TtsAlertAudio();
  }

  /// Supplies (and on first run creates) the backend's `deviceId`.
  late final DeviceIdProvider deviceIdProvider;

  /// Reads and writes the stored JWT session.
  late final SessionStore sessionStore;

  /// The app's only HTTP entry point.
  late final ApiClient apiClient;

  /// Login, registration, session restore and logout.
  late final AuthService authService;

  /// Viewing, adding and removing the driver's emergency contacts.
  late final EmergencyContactService emergencyContactService;

  /// Reading and updating the signed-in driver's own profile.
  ///
  /// Takes no driver id for the same reason the backend's `/me` endpoint takes
  /// none: the identity comes from the token, so there is no id here that a
  /// caller could pass wrongly and no way to ask about somebody else.
  late final DriverProfileService driverProfileService;

  /// Reporting a confirmed accident to the backend. The only object in the app
  /// that can reach the report endpoint.
  late final AccidentAlertService accidentAlertService;

  /// Reading back what the backend actually delivered for an accident.
  ///
  /// Separate from [accidentAlertService] because the two have opposite rules:
  /// a report is sent at most once and never retried, while a delivery status
  /// read changes nothing and may be repeated as often as the driver likes.
  late final AccidentDeliveryService accidentDeliveryService;

  /// Reading the signed-in driver's past accidents.
  ///
  /// Read-only like [accidentDeliveryService], and separate from it because
  /// "what was delivered for this crash" and "which crashes exist" are
  /// different questions with different answers.
  late final AccidentHistoryService accidentHistoryService;

  /// The device-facing GPS implementation, kept alongside [locationService]
  /// so a screen that needs to open the OS settings page can reach it without
  /// the service having to proxy every method.
  late final LocationSource locationSource;

  /// Reading the driver's current location, with the last fix cached.
  late final LocationService locationService;

  /// The device-facing accelerometer and gyroscope implementation.
  ///
  /// Exposed alongside [accidentDetectionService] so a caller that needs the
  /// raw streams - or a test asserting the service subscribed exactly once -
  /// can reach them without the service proxying every method.
  late final MotionSource motionSource;

  /// Reading the motion sensors and reporting a detected impact.
  ///
  /// Long-lived and shared: the detection screen starts and stops it, but the
  /// object outlives the screen so a detection is not lost when the driver
  /// navigates away.
  late final AccidentDetectionService accidentDetectionService;

  /// Deciding when a detected impact has become a reportable accident.
  ///
  /// Long-lived for the same reason the detection service is: an accident found
  /// while the driver is on another screen must still be offerable when they
  /// return.
  late final ConfirmedAccidentTrigger confirmedAccidentTrigger;

  /// Answers the backend's own "Are you OK?" prompt for a recorded accident.
  late final AccidentResponseService accidentResponseService;

  /// The alarm tone and the spoken "Are you OK?" prompt.
  ///
  /// Long-lived and shared, so the sound is not rebuilt when the confirmation
  /// screen is reopened and so sign-out can silence one object rather than
  /// hoping the screen was still mounted.
  late final AlertAudio alertAudio;

  /// Builds a confirmation flow for [driverId].
  ///
  /// A factory rather than a `late final` field because the flow is per-screen
  /// state: the record of "what this flow already answered" must not outlive the
  /// flow. The services it drives are shared, which is what keeps the report path
  /// single.
  ///
  /// The durations are injectable so a test can run a two-second countdown
  /// instead of thirty real ones.
  AccidentConfirmationController createConfirmationController({
    required int driverId,
    Duration? totalDuration,
    Duration? tickInterval,
    Duration? voiceInterval,
    int? maxVoicePrompts,
  }) {
    return AccidentConfirmationController(
      detection: accidentDetectionService,
      alertService: accidentAlertService,
      responseService: accidentResponseService,
      trigger: confirmedAccidentTrigger,
      driverId: driverId,
      audio: alertAudio,
      totalDuration: totalDuration,
      tickInterval: tickInterval,
      voiceInterval: voiceInterval,
      maxVoicePrompts: maxVoicePrompts,
    );
  }
}
