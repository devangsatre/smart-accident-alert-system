import 'package:flutter/material.dart';

import '../models/location_status.dart';

/// Explains why the app cannot locate the driver, and what to do about it.
///
/// One widget for every blocked state rather than a branch per status inside
/// the screen, because the layout is identical and only the words differ - and
/// the words are the whole point. "You refused permission" and "your GPS is
/// switched off" need different actions from the driver, and a generic "could
/// not get location" would leave them guessing.
///
/// The action offered is part of the message, not a fixed button: a permission
/// the platform will still prompt for gets a Retry, while one it will not gets
/// a route into the OS settings page, where the only possible fix lives.
class LocationStatusNotice extends StatelessWidget {
  const LocationStatusNotice({
    super.key,
    required this.status,
    required this.onRetry,
    required this.onOpenSettings,
  });

  /// Which blocked state to explain. Must not be [LocationStatus.granted];
  /// a granted status is not a notice the driver needs to read.
  final LocationStatus status;

  /// Asks for permission again, showing the OS prompt.
  final VoidCallback onRetry;

  /// Opens this app's OS settings page.
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final _NoticeCopy copy = _copyFor(status);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Container(
          width: 72,
          height: 72,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            shape: BoxShape.circle,
          ),
          child: Icon(
            copy.icon,
            size: 34,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 22),
        Text(
          copy.title,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          copy.body,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 26),

        // `deniedForever` is the one state where retrying is pointless - the
        // platform will not show a prompt again - so the primary action is the
        // settings route instead of a retry that would silently do nothing.
        if (status == LocationStatus.deniedForever)
          FilledButton.icon(
            onPressed: onOpenSettings,
            icon: const Icon(Icons.settings_outlined),
            label: const Text('Open settings'),
          )
        else
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.my_location_outlined),
            label: Text(copy.actionLabel),
          ),

        if (status == LocationStatus.deniedForever) ...<Widget>[
          const SizedBox(height: 10),
          TextButton(
            onPressed: onRetry,
            child: const Text('I have changed it - try again'),
          ),
        ],

        const SizedBox(height: 20),
        Text(
          'The app can still detect an impact without location. What it '
          'cannot do is tell your emergency contacts where you are.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  /// The wording for one blocked status.
  ///
  /// Private: the copy is an implementation detail of this widget, and keeping
  /// it in one switch means adding a status cannot leave a screen un-worded.
  static _NoticeCopy _copyFor(LocationStatus status) {
    return switch (status) {
      LocationStatus.denied => const _NoticeCopy(
        icon: Icons.location_off_outlined,
        title: 'Location permission needed',
        body:
            'The app needs permission to read your GPS position. It is only '
            'used to tell your emergency contacts where you are after an '
            'accident.',
        actionLabel: 'Allow location',
      ),
      LocationStatus.deniedForever => const _NoticeCopy(
        icon: Icons.location_disabled_outlined,
        title: 'Location is blocked',
        body:
            'Location permission was refused permanently, so the app cannot '
            'ask again. Turn it on for this app in your phone settings.',
        actionLabel: 'Open settings',
      ),
      LocationStatus.serviceDisabled => const _NoticeCopy(
        icon: Icons.gps_off_outlined,
        title: 'Location services are off',
        body:
            'This phone has location switched off entirely, so no app can read '
            'its position. Turn on Location in your phone settings.',
        actionLabel: 'Try again',
      ),
      // The only remaining blocked value. Reached when permission is fine and
      // services are on but no fix arrived in time - usually indoors.
      _ => const _NoticeCopy(
        icon: Icons.explore_off_outlined,
        title: 'No GPS signal',
        body:
            'A position could not be fixed. This usually means you are '
            'indoors or underground - try again near a window or outside.',
        actionLabel: 'Try again',
      ),
    };
  }
}

/// The icon and words for one blocked status.
class _NoticeCopy {
  const _NoticeCopy({
    required this.icon,
    required this.title,
    required this.body,
    required this.actionLabel,
  });

  final IconData icon;
  final String title;
  final String body;
  final String actionLabel;
}
