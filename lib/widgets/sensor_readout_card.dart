import 'package:flutter/material.dart';

/// A live reading from one motion sensor.
///
/// One widget for both the accelerometer and the gyroscope because their layout
/// is identical and only the units and the caption differ. It shows the
/// magnitude prominently - that is the number the detector actually judges - and
/// the three axes underneath, so the driver can see the raw shape of what the
/// sensor is reporting rather than only the derived figure.
///
/// The card is deliberately explicit about the three ways it can have nothing to
/// show: no reading yet, a reading and a highlighted condition, or a sensor that
/// cannot be read at all. An empty card that looks the same in all three cases
/// would leave a driver unable to tell "calm" from "broken".
class SensorReadoutCard extends StatelessWidget {
  /// Section heading, for example `Accelerometer`.
  const SensorReadoutCard({
    super.key,
    required this.title,
    required this.icon,
    required this.magnitude,
    required this.magnitudeCaption,
    required this.axes,
    required this.axesCaption,
    required this.emptyMessage,
    this.highlightLabel,
    this.errorMessage,
  });

  /// Name of the sensor being shown.
  final String title;

  /// Glyph for the heading.
  final IconData icon;

  /// The magnitude with its unit, or null before the first reading.
  final String? magnitude;

  /// Caption under the magnitude, for example `Magnitude (G)`.
  final String magnitudeCaption;

  /// The three axes with their unit, or null before the first reading.
  final String? axes;

  /// Caption above the axes, for example `x, y, z (m/s²)`.
  final String axesCaption;

  /// What to say when there is no reading and no error.
  final String emptyMessage;

  /// A condition worth flagging, for example a free-fall in progress.
  ///
  /// When set, the card is tinted and this line is shown. Null means nothing is
  /// notable, which is the normal case.
  final String? highlightLabel;

  /// Why this sensor cannot be read, or null.
  ///
  /// Takes precedence over [emptyMessage]: "we cannot read this" and "we have
  /// not read this yet" are different facts and must not share wording.
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String? error = errorMessage;
    final String? highlight = highlightLabel;
    final String? reading = magnitude;

    final bool isHighlighted = error == null && highlight != null;

    final Color background = error != null
        ? colors.errorContainer
        : isHighlighted
        ? colors.tertiaryContainer
        : colors.surfaceContainerHighest;

    final Color foreground = error != null
        ? colors.onErrorContainer
        : isHighlighted
        ? colors.onTertiaryContainer
        : colors.onSurfaceVariant;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (error != null)
                Icon(Icons.error_outline, size: 20, color: foreground),
            ],
          ),
          const SizedBox(height: 14),
          _buildBody(context, reading, foreground),
        ],
      ),
    );
  }

  /// Renders whichever of the four states applies.
  Widget _buildBody(BuildContext context, String? reading, Color foreground) {
    final ThemeData theme = Theme.of(context);
    final String? error = errorMessage;
    final String? highlight = highlightLabel;

    if (error != null) {
      return Text(
        error,
        style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
      );
    }

    if (reading == null) {
      return Text(
        emptyMessage,
        style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          reading,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          magnitudeCaption,
          style: theme.textTheme.labelMedium?.copyWith(
            color: foreground,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          axesCaption,
          style: theme.textTheme.labelMedium?.copyWith(
            color: foreground,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 4),
        // Wraps rather than truncating: a coordinate-style triple is exactly the
        // kind of value a driver may need to read out loud, and a clipped one is
        // worse than a wrapped one.
        Text(
          axes ?? '',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurface,
          ),
        ),
        if (highlight != null) ...<Widget>[
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Icon(Icons.info_outline, size: 16, color: foreground),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  highlight,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
