import 'package:flutter/material.dart';

import '../app_services.dart';
import '../controllers/accident_confirmation_controller.dart';
import '../models/detected_impact.dart';
import '../services/accident_detection_service.dart';
import 'accident_confirmation_screen.dart';

/// Puts the "Are you OK?" question on screen whenever a new impact is
/// detected, from wherever the driver happens to be.
///
/// This is the join Phase 5.2 was missing. The detector, the confirmation
/// controller and the confirmation screen all existed and all worked; nothing
/// connected them, so an impact lit up a diagnostic card and the app never
/// asked the one question it exists to ask.
///
/// **Why a host widget rather than the monitoring screen.** An accident does
/// not politely wait until the driver is looking at the monitoring screen. The
/// detection service is long-lived and shared, so an impact can arrive while the
/// driver is on the dashboard, the contacts list or the map - and if the prompt
/// lived on the monitoring screen, those impacts would be recorded and silently
/// never confirmed. Wrapping the signed-in shell instead means every screen is
/// inside the flow, and the prompt covers whatever was underneath.
///
/// **What it does not do.** It does not detect anything, decide anything or
/// send anything. It watches [AccidentDetectionService] for a new impact,
/// hands that impact to an [AccidentConfirmationController], and shows the
/// controller's screen. All the rules that matter - one flow per accident, one
/// answer, no alert on I'M OK, no network for a simulated impact - are enforced
/// by the controller, in one place, and this widget is deliberately too dumb to
/// bypass them.
class AccidentPromptHost extends StatefulWidget {
  /// [services] supplies the long-lived detection and reporting objects;
  /// [driverId] is the signed-in driver any report is filed against.
  ///
  /// [driverId] is passed rather than read from [services] for the same reason
  /// the monitoring screen takes it: a report must only ever be filed for the
  /// driver the shell was built for.
  const AccidentPromptHost({
    super.key,
    required this.services,
    required this.driverId,
    required this.child,
  });

  /// The shared app objects.
  final AppServices services;

  /// The signed-in driver's id, from the session.
  final int driverId;

  /// The shell to show while no question is being asked.
  final Widget child;

  @override
  State<AccidentPromptHost> createState() => _AccidentPromptHostState();
}

class _AccidentPromptHostState extends State<AccidentPromptHost>
    with WidgetsBindingObserver {
  /// The one flow this session can be running.
  ///
  /// Held for the host's lifetime and reused: [AccidentConfirmationController]
  /// refuses a second [AccidentConfirmationController.begin] while it is asking,
  /// which is what keeps a second impact from retargeting a question the driver
  /// is midway through answering, and accepts a fresh one once the previous flow
  /// has been dismissed.
  late final AccidentConfirmationController _confirmation;

  /// The moment of detection this host has already prompted for, or null.
  ///
  /// Seeded from whatever the detector is already holding in [initState], so a
  /// record left over from a previous session does not raise a question for a
  /// crash the driver has already dealt with.
  DateTime? _promptedAt;

  /// Whether the confirmation route is currently on the navigator.
  ///
  /// Without it, two notifications for the same impact could each push a screen
  /// before the first had finished animating in.
  bool _isRouteOpen = false;

  AccidentDetectionService get _detection =>
      widget.services.accidentDetectionService;

  @override
  void initState() {
    super.initState();

    _confirmation = widget.services.createConfirmationController(
      driverId: widget.driverId,
    );

    // Anything already detected belongs to the past, not to this session.
    _promptedAt = _detection.latestImpact?.detectedAt;

    _detection.addListener(_onDetectionChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _detection.removeListener(_onDetectionChanged);

    // Silences the alarm and stops the countdown. Reached on sign-out, because
    // the shell this host wraps is replaced then - which is exactly when an
    // alarm must stop, since the driver it was shouting at has gone.
    _confirmation.dispose();

    super.dispose();
  }

  /// Silences the alarm and prompt while the app is in the background.
  ///
  /// The countdown deliberately keeps running: the driver still needs the window
  /// to answer when they come back, and the alert must still go out if they do
  /// not. Only the sound stops, because an alarm ringing from inside a pocket
  /// helps nobody and would flatten the battery.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.inactive:
        _confirmation.suspendAudio();
      case AppLifecycleState.resumed:
        _confirmation.resumeAudio();
      case AppLifecycleState.detached:
        // The engine is going away; nothing can be shown or heard again.
        _confirmation.cancel();
    }
  }

  /// Opens the flow when the detector has accepted an impact it has not been
  /// asked about yet.
  ///
  /// Called on every notification from the detection service, including the two
  /// the service publishes as it enriches an impact with GPS and then with the
  /// post-impact speed. Those are new objects describing the same crash, so the
  /// comparison is on `detectedAt` rather than identity - the same rule
  /// `AccidentAlertController` uses to refuse a second report, and for the same
  /// reason: enrichment must not look like a second accident.
  void _onDetectionChanged() {
    final DetectedImpact? impact = _detection.latestImpact;

    if (impact == null || impact.detectedAt == _promptedAt) {
      return;
    }

    _promptedAt = impact.detectedAt;
    _ask(impact);
  }

  /// Starts the flow for [impact] and puts its screen up.
  ///
  /// The push is deferred to after the frame: this runs from a sensor-stream
  /// callback, which can land during a build, and pushing a route mid-build
  /// throws.
  void _ask(DetectedImpact impact) {
    _confirmation.begin(impact);

    if (_isRouteOpen) {
      return;
    }

    _isRouteOpen = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        _isRouteOpen = false;
        return;
      }

      Navigator.of(context)
          .push(
            // Full-screen and not dismissible while asking - the countdown
            // expiring really does raise the alert, so it cannot be swiped
            // away. `AccidentConfirmationScreen` enforces that with a
            // `PopScope`; this route only has to not offer a close button.
            MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (_) => AccidentConfirmationScreen(
                controller: _confirmation,
                onFinished: () => Navigator.of(context).maybePop(),
              ),
            ),
          )
          .whenComplete(() => _isRouteOpen = false);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
