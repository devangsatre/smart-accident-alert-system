import 'package:flutter/material.dart';

import '../utils/app_config.dart';

/// The app's name mark: a shield icon above the app name.
///
/// Shared by the splash screen and the temporary home screen so the identity
/// of the app is defined in exactly one place.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.iconSize = 72});

  /// Size of the shield icon in logical pixels.
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: EdgeInsets.all(iconSize * 0.28),
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.health_and_safety,
            size: iconSize,
            color: colors.onPrimaryContainer,
          ),
        ),
        const SizedBox(height: 24),
        Text(
          AppConfig.appName,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: colors.onSurface,
          ),
        ),
      ],
    );
  }
}
