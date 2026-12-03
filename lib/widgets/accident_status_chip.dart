import 'package:flutter/material.dart';

import '../models/accident_status.dart';

/// A small pill showing how far the backend took one accident.
///
/// Sits next to `SeverityBadge` on a history card and again on the detail
/// screen, so it is defined once. Severity and status answer different
/// questions - "how hard was the impact" versus "what did the system do about
/// it" - and the wording here is the backend's own, taken from
/// [AccidentStatus.label], so the app cannot drift into describing an outcome
/// the server did not record.
///
/// Colour is a second signal, never the first: the label is always present,
/// because a driver reading this after a crash may not separate the hues.
class AccidentStatusChip extends StatelessWidget {
  /// [status] is the value the backend sent. Nothing here derives it.
  const AccidentStatusChip({super.key, required this.status});

  /// The status to display.
  final AccidentStatus status;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final _StatusPalette palette = _paletteFor(status, theme.colorScheme);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(palette.icon, size: 14, color: palette.foreground),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              status.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: palette.foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Escalating container roles rather than hard-coded colours, so the chip
  /// keeps working in dark mode and matches the rest of the seeded palette.
  ///
  /// Two statuses are good news (the driver said they were OK, or nothing
  /// further will be sent) and get the calm role; the alerting one gets the
  /// error role; the in-flight ones stay neutral because the backend has not
  /// decided anything yet.
  static _StatusPalette _paletteFor(AccidentStatus status, ColorScheme colors) {
    return switch (status) {
      AccidentStatus.driverOk || AccidentStatus.cancelled => _StatusPalette(
        background: colors.secondaryContainer,
        foreground: colors.onSecondaryContainer,
        icon: Icons.check_circle_outline,
      ),
      AccidentStatus.alertSent => _StatusPalette(
        background: colors.errorContainer,
        foreground: colors.onErrorContainer,
        icon: Icons.campaign_outlined,
      ),
      AccidentStatus.confirming || AccidentStatus.confirmed => _StatusPalette(
        background: colors.tertiaryContainer,
        foreground: colors.onTertiaryContainer,
        icon: Icons.hourglass_bottom,
      ),
      AccidentStatus.detected => _StatusPalette(
        background: colors.surfaceContainerHighest,
        foreground: colors.onSurfaceVariant,
        icon: Icons.fiber_manual_record,
      ),
    };
  }
}

/// The colours and glyph for one status.
class _StatusPalette {
  const _StatusPalette({
    required this.background,
    required this.foreground,
    required this.icon,
  });

  final Color background;
  final Color foreground;
  final IconData icon;
}
