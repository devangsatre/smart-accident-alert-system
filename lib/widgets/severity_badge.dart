import 'package:flutter/material.dart';

import '../models/accident_severity.dart';

/// A pill showing which severity band an impact fell into.
///
/// Colour alone would not be enough - some drivers cannot separate the hues, and
/// the badge is read at a glance after a crash - so the band is carried by the
/// label and the icon as well. The colours come from the theme's container
/// roles rather than hard-coded values, so the badge keeps working in dark mode
/// and does not fight the seeded palette the rest of the app uses.
class SeverityBadge extends StatelessWidget {
  /// [severity] is the band to show. Nothing here recomputes it: the value
  /// shown is the one `AccidentSeverity.classify` produced from the impact.
  const SeverityBadge({super.key, required this.severity});

  /// The band to display.
  final AccidentSeverity severity;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final _SeverityPalette palette = _paletteFor(severity, colors);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(palette.icon, size: 16, color: palette.foreground),
          const SizedBox(width: 7),
          Text(
            '${severity.label} severity',
            style: theme.textTheme.labelLarge?.copyWith(
              color: palette.foreground,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  /// The container/on-container pair for one band.
  ///
  /// Escalating roles rather than escalating hues: secondary for LOW,
  /// tertiary for MEDIUM, error for HIGH. Material derives all three from the
  /// same seed, so they stay legible together and adapt to brightness.
  static _SeverityPalette _paletteFor(
    AccidentSeverity severity,
    ColorScheme colors,
  ) {
    return switch (severity) {
      AccidentSeverity.low => _SeverityPalette(
        background: colors.secondaryContainer,
        foreground: colors.onSecondaryContainer,
        icon: Icons.check_circle_outline,
      ),
      AccidentSeverity.medium => _SeverityPalette(
        background: colors.tertiaryContainer,
        foreground: colors.onTertiaryContainer,
        icon: Icons.warning_amber_outlined,
      ),
      AccidentSeverity.high => _SeverityPalette(
        background: colors.errorContainer,
        foreground: colors.onErrorContainer,
        icon: Icons.report_outlined,
      ),
    };
  }
}

/// The three colours and the glyph for one severity band.
class _SeverityPalette {
  const _SeverityPalette({
    required this.background,
    required this.foreground,
    required this.icon,
  });

  final Color background;
  final Color foreground;
  final IconData icon;
}
