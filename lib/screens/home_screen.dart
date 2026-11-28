import 'package:flutter/material.dart';

import '../app_services.dart';
import '../models/auth_session.dart';
import '../utils/app_config.dart';
import '../widgets/home_action_tile.dart';
import '../widgets/info_card.dart';
import 'accident_monitor_screen.dart';
import 'emergency_contacts_screen.dart';
import 'feature_placeholder_screen.dart';
import 'location_screen.dart';
import 'login_screen.dart';

/// The signed-in home screen: what the driver sees after a successful login.
///
/// It answers two questions. "Who am I signed in as?" - the session the
/// backend issued, shown plainly. And "where do I go next?" - one entry point
/// per destination the product will eventually have.
///
/// Only Emergency contacts is built; the rest route to
/// [FeaturePlaceholderScreen] so the navigation shape is settled without
/// pretending the features exist. Sensors, GPS, alerting, history and profile
/// editing are deliberately out of scope here.
///
/// The sign-out path is local only: the backend's tokens are stateless, so
/// deleting the stored token is the whole operation.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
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
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _isSigningOut = false;

  /// Ends the session locally and returns to the login screen.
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
        builder: (_) =>
            LoginScreen(services: widget.services, deviceId: widget.deviceId),
      ),
    );
  }

  /// Pushes one of the destinations. The dashboard stays underneath, so the
  /// system back button always returns here.
  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        // No back button: the login screen was replaced, not stacked on top.
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Signed in',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),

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

              const SizedBox(height: 24),
              Text(
                'Safety features',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              ..._buildActions(),

              const SizedBox(height: 12),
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

  /// One tile per destination. Order runs from the features that protect the
  /// driver outward to the ones that configure the app.
  List<Widget> _buildActions() {
    return <Widget>[
      HomeActionTile(
        icon: Icons.sensors_outlined,
        title: 'Accident monitoring',
        subtitle: 'Watch the sensors and check that an impact is detected.',
        onTap: () => _open(
          AccidentMonitorScreen(
            services: widget.services,
            driverId: widget.session.driverId,
          ),
        ),
      ),
      HomeActionTile(
        icon: Icons.contacts_outlined,
        title: 'Emergency contacts',
        subtitle: 'The people who are told when you cannot respond.',
        onTap: () => _open(
          EmergencyContactsScreen(
            services: widget.services,
            driverId: widget.session.driverId,
          ),
        ),
      ),
      HomeActionTile(
        icon: Icons.location_on_outlined,
        title: 'Location',
        subtitle: 'Share where you are while the app is watching.',
        onTap: () => _open(LocationScreen(services: widget.services)),
      ),
      HomeActionTile(
        icon: Icons.history_outlined,
        title: 'Accident history',
        subtitle: 'Past accidents and how each one was resolved.',
        onTap: () => _open(
          const FeaturePlaceholderScreen(
            title: 'Accident history',
            icon: Icons.history_outlined,
            summary:
                'The accident log is built in a later phase, once accidents '
                'can be recorded from this app.',
            plannedFor: 'Phase 5',
          ),
        ),
      ),
      HomeActionTile(
        icon: Icons.person_outline,
        title: 'Profile',
        subtitle: 'Your account, vehicle and blood group.',
        onTap: () => _open(
          const FeaturePlaceholderScreen(
            title: 'Profile',
            icon: Icons.person_outline,
            summary:
                'Editing your details is built in a later phase. What the '
                'backend holds today is shown above.',
            plannedFor: 'Phase 5',
          ),
        ),
      ),
    ];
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
