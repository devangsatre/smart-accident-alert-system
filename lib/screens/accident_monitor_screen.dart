import 'package:flutter/material.dart';

import '../app_services.dart';
import '../controllers/accident_alert_controller.dart';
import '../controllers/accident_delivery_controller.dart';
import '../models/accident_severity.dart';
import '../models/detected_impact.dart';
import '../models/detection_state.dart';
import '../models/location_sample.dart';
import '../sensors/impact_simulator.dart';
import '../services/accident_detection_service.dart';
import '../widgets/accident_alert_panel.dart';
import '../widgets/delivery_status_panel.dart';
import '../widgets/detection_status_panel.dart';
import '../widgets/detection_test_panel.dart';
import '../widgets/impact_report_card.dart';
import '../widgets/info_card.dart';
import '../widgets/sensor_readout_card.dart';

/// The monitoring screen: what the sensors are reading, what the detector makes
/// of it, and what to do with a detected impact.
///
/// It answers three questions a driver or a developer has to be able to answer
/// before the feature can be trusted at all:
///
/// * Are the sensors actually being read, and what are they reporting?
/// * Would an impact be recognised, and at what severity?
/// * Would a dropped phone be flagged rather than mistaken for a crash?
///
/// The third question is why the simulation controls are here and in the app
/// rather than only in the test suite. On a desk there is no way to produce a
/// controlled 15 G spike, and a detector whose thresholds are never exercised on
/// real hardware is a detector nobody has checked.
///
/// **The confirmation prompt is not here.** A detected impact opens the
/// "Are you OK?" screen through `AccidentPromptHost`, which wraps the whole
/// signed-in shell - an accident can happen on any screen, and a question that
/// only appeared while the driver happened to be looking at this one would
/// leave the rest of the app silently unconfirmed. This screen stays a
/// diagnostic view of the same long-lived detection service.
///
/// Detection itself still sends nothing: `AccidentDetectionService` has no HTTP
/// client and no route to the backend. The sending is a separate, deliberate
/// step - [AccidentAlertPanel] at the foot of the screen, driven by
/// `AccidentAlertController` - and it is now the fallback for an impact whose
/// prompt has already been answered or dismissed.
class AccidentMonitorScreen extends StatefulWidget {
  /// The shared app objects, from which the detection and reporting services
  /// are taken, and [driverId] - the signed-in driver a report is filed
  /// against.
  const AccidentMonitorScreen({
    super.key,
    required this.services,
    required this.driverId,
  });

  /// Shared app objects, supplied by the home screen.
  final AppServices services;

  /// The signed-in driver's id, taken from the session.
  ///
  /// Passed in rather than read from [services] so the screen cannot report an
  /// accident for a driver it is not signed in as.
  final int driverId;

  @override
  State<AccidentMonitorScreen> createState() => _AccidentMonitorScreenState();
}

class _AccidentMonitorScreenState extends State<AccidentMonitorScreen> {
  /// The service this screen drives and displays.
  AccidentDetectionService get _detection =>
      widget.services.accidentDetectionService;

  /// Reports a confirmed accident, exactly once.
  ///
  /// Built here rather than taken from `AppServices` because it is per-screen
  /// state: the trigger it reads is shared and long-lived, but the record of
  /// "what has this screen already sent" is not, and recreating it whenever the
  /// screen is opened keeps a stale result from a previous visit from being
  /// shown as if it were current.
  late final AccidentAlertController _alertController;

  /// Reads back what the backend actually delivered for the reported accident.
  ///
  /// A separate controller from [_alertController] because the two have opposite
  /// rules: a report is sent at most once and never retried, while this read
  /// changes nothing and may be repeated. See `AccidentDeliveryController`.
  late final AccidentDeliveryController _deliveryController;

  /// The last accident id this screen pointed the delivery controller at.
  ///
  /// Needed because the alert controller publishes the accepted accident, and
  /// re-pointing the delivery controller on every notification would clear its
  /// state on every unrelated rebuild. Only a change of accident id should.
  int? _deliveryAccidentId;

  @override
  void initState() {
    super.initState();
    _alertController = AccidentAlertController(
      service: widget.services.accidentAlertService,
      trigger: widget.services.confirmedAccidentTrigger,
      driverId: widget.driverId,
    );
    _alertController.addListener(_syncDeliveryAccident);

    _deliveryController = AccidentDeliveryController(
      service: widget.services.accidentDeliveryService,
    );
  }

  @override
  void dispose() {
    _alertController.removeListener(_syncDeliveryAccident);
    _deliveryController.dispose();
    _alertController.dispose();
    super.dispose();
  }

  /// Points the delivery controller at the accident the alert controller last
  /// accepted, if it has changed.
  ///
  /// Called on every alert-controller notification, which is why it compares
  /// ids first: `setAccident` clears the previous reading when the id changes,
  /// and calling it with the same id is a no-op by design.
  void _syncDeliveryAccident() {
    final int? acceptedId = _alertController.lastAcceptedAccident?.id;

    if (acceptedId == _deliveryAccidentId) {
      return;
    }

    _deliveryAccidentId = acceptedId;
    _deliveryController.setAccident(acceptedId);
  }

  /// Starts or stops monitoring.
  Future<void> _setMonitoring({required bool enabled}) async {
    if (enabled) {
      await _detection.start();
      return;
    }

    await _detection.stop();
  }

  /// Feeds an impact with no free-fall before it.
  void _simulateImpact(AccidentSeverity severity) {
    _submit(ImpactSimulator.impact(severity));
  }

  /// Feeds a free-fall followed by an impact.
  void _simulateDrop(AccidentSeverity severity) {
    _submit(ImpactSimulator.freeFallThenImpact(severity));
  }

  /// Sends a simulated set through the service, **marked as a test**.
  ///
  /// Goes through [AccidentDetectionService.submitSimulatedMotion] rather than
  /// the plain sample entry points, and that is a safety requirement rather than
  /// a convenience. The mark it applies is what the confirmation flow checks
  /// before it will contact the server, so a button labelled "simulate" can
  /// never file a real accident or place a real ambulance call. Feeding these in
  /// as ordinary samples - which this screen used to do - made the safe test
  /// mode a label on a button rather than a property of the event.
  void _submit(SimulatedMotion motion) {
    _detection.submitSimulatedMotion(motion);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Accident monitoring')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _detection,
          builder: (BuildContext context, Widget? child) {
            // A single, non-lazy scroll view rather than a `ListView`: this
            // screen is a short, fixed set of cards, and building all of them
            // keeps the whole page in the widget tree at once. A lazy list
            // culls whatever has scrolled out of the viewport, which here would
            // silently hide the status panel the moment the driver scrolled to
            // the test buttons - and it is also what the app's other
            // diagnostic screens (home, emergency contacts) do.
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _buildBody(context),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Every section, in the order a driver would want them: what it is doing,
  /// then what it is reading, then what it found, then how to try it.
  List<Widget> _buildBody(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AccidentDetectionService detection = _detection;
    final DetectionState state = detection.state;

    return <Widget>[
      DetectionStatusPanel(
        state: state,
        impactCount: detection.impactCount,
        accelerometerError: detection.accelerometerError,
      ),

      const SizedBox(height: 16),
      _buildMonitorSwitch(context),

      const SizedBox(height: 24),
      _sectionHeading(context, 'Live readings'),
      const SizedBox(height: 12),

      SensorReadoutCard(
        title: 'Accelerometer',
        icon: Icons.speed_outlined,
        magnitude: detection.latestAccelerometer?.formattedMagnitudeG,
        magnitudeCaption: 'Magnitude, gravity included',
        axes: detection.latestAccelerometer?.formattedAxesMs2,
        axesCaption: 'x, y, z (m/s²)',
        emptyMessage:
            'No reading yet. Turn monitoring on to start reading the '
            'accelerometer.',
        highlightLabel: _accelerometerHighlight(state),
        errorMessage: detection.accelerometerError,
      ),

      const SizedBox(height: 12),

      SensorReadoutCard(
        title: 'Gyroscope',
        icon: Icons.threesixty_outlined,
        magnitude: detection.latestRotation?.formattedMagnitudeDegreesPerSec,
        magnitudeCaption: 'Rotation rate',
        axes: detection.latestRotation?.formattedAxesRadPerSec,
        axesCaption: 'x, y, z (rad/s)',
        emptyMessage:
            'No rotation reading yet. It is recorded with an impact but never '
            'decides one.',
        errorMessage: detection.gyroscopeError,
      ),

      const SizedBox(height: 24),
      _sectionHeading(context, 'Location'),
      const SizedBox(height: 12),
      _buildLocationContext(context),

      const SizedBox(height: 24),
      _buildImpactSection(context),

      const SizedBox(height: 24),
      _sectionHeading(context, 'Sending'),
      const SizedBox(height: 12),
      // The one place the app can send. Kept below the record it applies to, so
      // the driver reads what was detected before being offered the button that
      // reports it.
      //
      // Rebuilt on the alert controller's own notifications as well as the
      // detector's: the panel's state - whether a send is in flight, and what
      // came back from the last one - lives on that controller, and this tree is
      // already inside a `ListenableBuilder` for the detector, so the panel
      // would otherwise show a stale "send" button after the outcome arrived.
      ListenableBuilder(
        listenable: _alertController,
        builder: (BuildContext context, Widget? child) => AccidentAlertPanel(
          controller: _alertController,
          onClearAccident: _detection.clearLastImpact,
        ),
      ),

      const SizedBox(height: 16),
      // The read side of the report above: who the server actually told, and
      // whether each attempt worked. Placed under the send panel because it is
      // about the report that panel made, and it stays useful after the send
      // outcome has been dismissed.
      ListenableBuilder(
        listenable: _deliveryController,
        builder: (BuildContext context, Widget? child) =>
            DeliveryStatusPanel(controller: _deliveryController),
      ),

      const SizedBox(height: 24),
      DetectionTestPanel(
        isEnabled: detection.isMonitoring,
        onSimulateImpact: _simulateImpact,
        onSimulateDrop: _simulateDrop,
      ),

      const SizedBox(height: 16),
      Text(
        'The sensors and the detector run inside the app only. Pressing a test '
        'button simulates an impact, which opens the "Are you OK?" question '
        'exactly as a real one would - but a simulated impact is marked as a '
        'test, so answering it sends nothing and places no call.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    ];
  }

  /// A section caption, matching the home screen's heading style.
  Widget _sectionHeading(BuildContext context, String text) {
    return Text(
      text,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w700),
    );
  }

  /// The start/stop control, with copy that matches what each state does.
  Widget _buildMonitorSwitch(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool isMonitoring = _detection.isMonitoring;

    // A `Material` rather than a `Container`: `SwitchListTile` paints its own
    // tile and ink splash on the nearest `Material` ancestor, and a decorated
    // `Container` between the two would hide both - which Flutter asserts on in
    // debug builds. Giving the surface its own `Material` keeps the rounded
    // background and the ripple working together.
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
        child: SwitchListTile(
          value: isMonitoring,
          onChanged: (bool enabled) => _setMonitoring(enabled: enabled),
          contentPadding: EdgeInsets.zero,
          title: const Text('Monitor the sensors'),
          subtitle: Text(
            isMonitoring
                ? 'Running. It keeps running while the app stays open, even if '
                      'you leave this screen.'
                : 'Reads both sensors and checks every reading against the '
                      'impact threshold.',
          ),
        ),
      ),
    );
  }

  /// What the accelerometer card flags, given the detector's state.
  ///
  /// Only the two states that mean something about the accelerometer are
  /// flagged; `monitoring` and `stopped` say nothing that the size of the
  /// reading does not already say.
  String? _accelerometerHighlight(DetectionState state) => switch (state) {
    DetectionState.freeFall =>
      'Free fall in progress. An impact now would be flagged as a possible '
          'dropped phone.',
    DetectionState.cooldown => 'An impact has just been recorded.',
    DetectionState.stopped || DetectionState.monitoring => null,
  };

  /// The GPS figures the false-accident checks depend on.
  ///
  /// Shown even when monitoring is off, because a driver who has not yet granted
  /// location permission needs to see why the speed checks would not run - and
  /// this screen is the only place that says so before an impact happens.
  Widget _buildLocationContext(BuildContext context) {
    final AccidentDetectionService detection = _detection;
    final double? speed = detection.currentSpeedKmh;
    final LocationSample? fix = detection.locationFix;

    return InfoCard(
      title: 'Position for the checks',
      icon: Icons.explore_outlined,
      rows: <InfoRow>[
        InfoRow(
          label: 'Current speed',
          value: speed == null
              ? 'No GPS speed yet. Without one, the two speed checks cannot '
                    'run - grant location permission and take a fix on the '
                    'Location screen.'
              : '${speed.toStringAsFixed(1)} km/h, used as the speed before any '
                    'impact.',
        ),
        InfoRow(
          label: 'Coordinates',
          value: fix == null ? 'No GPS fix yet.' : fix.formattedCoordinates,
          selectable: fix != null,
        ),
      ],
    );
  }

  /// The last impact, or an explanation of why there is not one.
  Widget _buildImpactSection(BuildContext context) {
    final DetectedImpact? impact = _detection.latestImpact;

    if (impact == null) {
      return InfoCard(
        title: 'Last impact',
        icon: Icons.crisis_alert_outlined,
        rows: <InfoRow>[
          InfoRow(
            label: 'Nothing detected',
            value: _detection.isMonitoring
                ? 'No impact has been detected in this session. Every reading '
                      'is being checked.'
                : 'Monitoring is off, so nothing is being checked. Turn it on '
                      'above, then use the test buttons below to see a '
                      'detection end to end.',
          ),
        ],
      );
    }

    return ImpactReportCard(
      impact: impact,
      onClear: _detection.clearLastImpact,
    );
  }
}
