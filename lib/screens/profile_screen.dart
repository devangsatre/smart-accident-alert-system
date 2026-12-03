import 'package:flutter/material.dart';

import '../app_services.dart';
import '../controllers/driver_profile_controller.dart';
import '../models/driver_profile.dart';
import '../widgets/info_card.dart';
import 'edit_profile_screen.dart';

/// The signed-in driver's own profile.
///
/// Four states, all reachable and all shown:
///
/// * **Loading** - the first read has not answered yet.
/// * **Loaded** - the record `GET /api/driver/me` returned, laid out in cards.
/// * **Failed** - the backend's own wording, with a retry, unless the failure
///   was a rejected token, in which case retrying cannot help and the screen
///   says so instead.
/// * **Saved** - after the edit form returns, a snackbar confirms the change
///   and the cards show the record the *server* stored, not what was typed.
///
/// Nothing here takes a driver id. `/api/driver/me` derives it from the token,
/// so this screen can only ever show the caller's own profile (ANALYSIS.md F5).
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.services});

  /// Shared app objects, supplied by the home screen.
  final AppServices services;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final DriverProfileController _controller = DriverProfileController(
    service: widget.services.driverProfileService,
  );

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
    _controller.load();
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    super.dispose();
  }

  /// Rebuilds for every controller change.
  ///
  /// The controller is a [ChangeNotifier] rather than a `setState`-per-call
  /// because the same object also drives the edit form; a change made there -
  /// a successful save - has to be reflected here without this screen polling.
  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  /// Opens the edit form and confirms the change when it returns true.
  ///
  /// The form writes through the same [DriverProfileController], so the profile
  /// it saved is already on [_controller] by the time it pops - there is no
  /// second read here, and no window in which the cards could show stale
  /// values.
  Future<void> _edit() async {
    final bool? saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EditProfileScreen(controller: _controller),
      ),
    );

    if (!mounted || saved != true) {
      return;
    }

    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Profile updated.')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_controller.isLoading && !_controller.hasProfile) {
      return const Center(child: CircularProgressIndicator());
    }

    final DriverProfile? profile = _controller.profile;

    if (profile == null) {
      return _buildError();
    }

    return RefreshIndicator(
      onRefresh: _controller.load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          _buildHeader(profile),
          const SizedBox(height: 20),
          _buildDetails(profile),
          const SizedBox(height: 16),
          _buildReadOnlyDetails(profile),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _edit,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit profile'),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(DriverProfile profile) {
    final ThemeData theme = Theme.of(context);

    return Row(
      children: [
        CircleAvatar(
          radius: 30,
          backgroundColor: theme.colorScheme.primaryContainer,
          child: Text(
            _initials(profile.name),
            style: theme.textTheme.titleLarge?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                profile.name,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                profile.email,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDetails(DriverProfile profile) {
    return InfoCard(
      title: 'Your details',
      icon: Icons.person_outline,
      rows: [
        InfoRow(label: 'Name', value: profile.name),
        InfoRow(label: 'Phone', value: profile.phone),
        InfoRow(
          label: 'Vehicle number',
          value: profile.vehicleNumber ?? 'Not provided',
        ),
        InfoRow(
          label: 'Blood group',
          value: profile.bloodGroup ?? 'Not provided',
        ),
      ],
    );
  }

  Widget _buildReadOnlyDetails(DriverProfile profile) {
    return InfoCard(
      title: 'Account',
      icon: Icons.lock_outline,
      rows: [
        InfoRow(label: 'Email', value: profile.email),
        InfoRow(label: 'Driver ID', value: profile.id.toString()),
        InfoRow(label: 'Device ID', value: profile.deviceId, selectable: true),
        InfoRow(
          label: 'Status',
          value: profile.isActive ? 'Active' : 'Deactivated',
        ),
      ],
    );
  }

  Widget _buildError() {
    final ThemeData theme = Theme.of(context);
    final String message =
        _controller.error?.message ?? 'Could not load your profile.';
    final bool canRetry = !_controller.requiresSignIn;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_outlined,
              size: 56,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 18),
            Text(
              'Could not load your profile',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            if (canRetry)
              FilledButton(
                onPressed: _controller.load,
                child: const Text('Retry'),
              ),
          ],
        ),
      ),
    );
  }

  /// Up to two initials for the avatar, or a person icon's worth of nothing.
  ///
  /// A blank name is not a reason to render an empty circle with no clue, so
  /// it falls back to a single character rather than throwing on `substring`.
  static String _initials(String name) {
    final List<String> parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((String part) => part.isNotEmpty)
        .toList(growable: false);

    if (parts.isEmpty) {
      return '?';
    }
    if (parts.length == 1) {
      return parts.first.characters.first.toUpperCase();
    }

    return (parts.first.characters.first + parts[1].characters.first)
        .toUpperCase();
  }
}
