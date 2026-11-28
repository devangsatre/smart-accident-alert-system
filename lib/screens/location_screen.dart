import 'dart:async';

import 'package:flutter/material.dart';

import '../app_services.dart';
import '../models/location_sample.dart';
import '../models/location_status.dart';
import '../sensors/location_source.dart';
import '../utils/app_config.dart';
import '../widgets/location_fix_card.dart';
import '../widgets/location_status_notice.dart';

/// Where the app currently thinks the driver is.
///
/// The screen exists for three reasons: to get the permission granted in the
/// first place, to show the driver the coordinates an alert would carry (so a
/// wrong fix is visible before it matters), and to keep
/// [LocationService.latestFix] warm so a crash detected later can name a
/// location without needing a fresh fix - which, with a damaged phone, is the
/// least likely thing to work.
///
/// All four states the task calls for are reachable and shown: permission
/// granted, permission denied, permission permanently denied, and services
/// unavailable/no-fix. The first two are worth retrying, so they offer a
/// retry; the permanent one cannot be fixed in-app, so it sends the driver to
/// the OS settings page instead.
class LocationScreen extends StatefulWidget {
  const LocationScreen({super.key, required this.services});

  /// Shared app objects, supplied by the home screen.
  final AppServices services;

  @override
  State<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends State<LocationScreen> {
  /// The current permission/service situation, or null while still checking.
  LocationStatus? _status;

  /// The latest fix, or null when none has been taken yet.
  LocationSample? _fix;

  /// Why no fix could be taken, when the last attempt failed.
  String? _fixError;

  /// Whether a status check or a fix is in flight, which drives the spinner.
  bool _isBusy = true;

  /// Whether the periodic refresh is switched on.
  ///
  /// Off by default: a safety app has no business burning battery on GPS for
  /// a screen nobody may be looking at. The driver can turn it on when they
  /// actually want live coordinates.
  bool _isTracking = false;

  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    // The timer holds a reference to this State; leaving it running would
    // call setState on a disposed widget and keep the GPS awake.
    _refreshTimer?.cancel();
    super.dispose();
  }

  /// Checks the current status, then takes a fix when that is possible.
  ///
  /// The one entry point for entry, retry, and pull-to-refresh, so all three
  /// paths behave identically.
  Future<void> _refresh() async {
    setState(() {
      _isBusy = true;
      _fixError = null;
    });

    final LocationStatus status = await widget.services.locationService
        .checkStatus();

    if (!mounted) {
      return;
    }

    if (status.isBlocked) {
      setState(() {
        _status = status;
        _isBusy = false;
      });
      return;
    }

    setState(() => _status = status);
    await _takeFix();
  }

  /// Asks for permission and, if granted, immediately takes a fix.
  ///
  /// Asking and then acting in one step is deliberate: the driver's intent in
  /// tapping "Allow location" is to see their coordinates, not to grant a
  /// permission and then tap something else.
  Future<void> _requestPermission() async {
    setState(() {
      _isBusy = true;
      _fixError = null;
    });

    final LocationStatus status = await widget.services.locationService
        .requestPermission();

    if (!mounted) {
      return;
    }

    setState(() => _status = status);

    if (status.isBlocked) {
      setState(() => _isBusy = false);
      return;
    }

    await _takeFix();
  }

  /// Takes one fix, reporting a failure in place rather than as a dialog.
  Future<void> _takeFix() async {
    try {
      final LocationSample fix = await widget.services.locationService
          .takeFix();

      if (!mounted) {
        return;
      }

      setState(() {
        _fix = fix;
        _fixError = null;
        _isBusy = false;
      });
    } on LocationUnavailableException catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _fixError = error.message;
        _isBusy = false;
      });
    }
  }

  /// Starts or stops the periodic fix.
  void _toggleTracking() {
    setState(() => _isTracking = !_isTracking);

    _refreshTimer?.cancel();

    if (!_isTracking) {
      return;
    }

    _refreshTimer = Timer.periodic(
      AppConfig.locationRefreshInterval,
      (_) => _takeFix(),
    );
  }

  /// Opens the OS settings page, for a permission that can no longer be
  /// prompted for.
  Future<void> _openSettings() async {
    await widget.services.locationSource.openAppSettings();
  }

  @override
  Widget build(BuildContext context) {
    final LocationStatus? status = _status;

    return Scaffold(
      appBar: AppBar(title: const Text('Location')),
      body: SafeArea(
        child: RefreshIndicator(
          // Disabled while blocked: there is nothing to refresh, and letting
          // the gesture run would silently do nothing.
          onRefresh: status == null || status.isBlocked
              ? () async {}
              : _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            children: _buildBody(status),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildBody(LocationStatus? status) {
    if (status == null || _isBusy) {
      return const <Widget>[
        SizedBox(height: 120),
        Center(child: CircularProgressIndicator()),
      ];
    }

    if (status.isBlocked) {
      return <Widget>[
        LocationStatusNotice(
          status: status,
          onRetry: _requestPermission,
          onOpenSettings: _openSettings,
        ),
      ];
    }

    return <Widget>[
      LocationFixCard(
        fix: _fix,
        errorMessage: _fixError,
        isTracking: _isTracking,
        onToggleTracking: _toggleTracking,
        onRetry: _takeFix,
      ),
    ];
  }
}
