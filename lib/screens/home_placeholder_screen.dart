import 'package:flutter/material.dart';

import '../app_services.dart';
import '../models/auth_session.dart';
import '../utils/app_config.dart';
import '../widgets/app_logo.dart';
import '../widgets/info_card.dart';
import 'login_screen.dart';

/// What the driver sees immediately after signing in.
///
/// Still a placeholder rather than a dashboard - Phase 2 only needs somewhere
/// to land that proves the session is real and offers a way out. It shows the
/// session the backend issued (name, email, driver id, token expiry) next to
/// the configuration it was issued against, which is exactly what is useful
/// when something is not working.
///
/// The emergency controls that will eventually live here are out of scope.
class HomePlaceholderScreen extends StatefulWidget {
  const HomePlaceholderScreen({
    super.key,
    required this.services,
    required this.deviceId,
    required this.session,
  });

  /// Shared app objects, supplied by the screen that signed the driver in.
  final AppServices services;

  /// This installation's stored device id.
  final String deviceId;

  /// The session to display and to end on sign-out.
  final AuthSession session;

  @override
  State<HomePlaceholderScreen> createState() => _HomePlaceholderScreenState();
}

class _HomePlaceholderScreenState extends State<HomePlaceholderScreen> {
  bool _isSigningOut = false;

  /// Ends the session locally and returns to the login screen.
  ///
  /// The backend's tokens are stateless, so there is nothing to revoke
  /// server-side: deleting the stored token is the whole operation.
  Future<void> _signOut() async {
    if (_isSigningOut) {
      return;
    }

    setState(() => _isSigningOut = true);

    try {
      await widget.services.authService.logout();
    } catch (_) {
      // Secure storage refused to clear. Staying signed in and saying so is
      // better than pretending the sign-out worked.
      if (!mounted) {
        return;
      }
      setState(() => _isSigningOut = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not sign out on this device. Try again.'),
        ),
      );
      return;
    }

    if (!mounted) {
      return;
    }

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => LoginScreen(
          services: widget.services,
          deviceId: widget.deviceId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Setup check'),
        // No back button: the login screen was replaced, not stacked on top.
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: AppLogo(iconSize: 56)),
              const SizedBox(height: 16),
              Text(
                'Signed in. Phases 3 and beyond add the accident features.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 28),

              InfoCard(
                title: 'Signed in as',
                icon: Icons.badge_outlined,
                rows: [
                  InfoRow(label: 'Name', value: widget.session.name),
                  InfoRow(label: 'Email', value: widget.session.email),
                  InfoRow(
                    label: 'Driver ID',
                    value: widget.session.driverId.toString(),
                  ),
                  InfoRow(
                    label: 'Session expires',
                    value: _describeExpiry(widget.session),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              InfoCard(
                title: 'Backend connection',
                icon: Icons.dns_outlined,
                rows: [
                  const InfoRow(label: 'Base URL', value: AppConfig.apiBaseUrl),
                  InfoRow(
                    label: 'Auth scheme',
                    value:
                        '${widget.session.tokenType} token held in secure '
                        'storage',
                  ),
                  const InfoRow(
                    label: 'Token preview',
                    value:
                        'Shown for debugging only - the signing secret stays '
                        'on the server.',
                  ),
                ],
              ),

              const SizedBox(height: 16),

              InfoCard(
                title: 'This device',
                icon: Icons.phone_android_outlined,
                rows: [
                  InfoRow(
                    label: 'Device ID',
                    value: widget.deviceId,
                    selectable: true,
                  ),
                  const InfoRow(
                    label: 'Persistence',
                    value:
                        'Close the app completely and reopen it - you should '
                        'come back signed in without typing your password.',
                  ),
                ],
              ),

              const SizedBox(height: 28),

              OutlinedButton(
                onPressed: _isSigningOut ? null : _signOut,
                child: const Text('Sign out'),
              ),

              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  /// Renders the token's expiry, or says so when the token carried none.
  String _describeExpiry(AuthSession session) {
    final DateTime? expiry = session.expiresAt;

    if (expiry == null) {
      return 'Not stated by the server';
    }

    return '${_formatDateTime(expiry)} '
        '(${_describeRemainingTime(expiry)})';
  }

  String _describeRemainingTime(DateTime expiry) {
    final Duration remaining = expiry.difference(DateTime.now());

    if (remaining.isNegative) {
      return 'already expired';
    }
    if (remaining.inHours >= 1) {
      return 'in about ${remaining.inHours} h';
    }
    return 'in about ${remaining.inMinutes} min';
  }

  /// `19 Sep 2026, 17:04` - built by hand to avoid pulling in `intl` for a
  /// single diagnostic line.
  String _formatDateTime(DateTime value) {
    const List<String> months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    final String hour = value.hour.toString().padLeft(2, '0');
    final String minute = value.minute.toString().padLeft(2, '0');

    return '${value.day} ${months[value.month - 1]} ${value.year}, '
        '$hour:$minute';
  }
}
