import 'package:flutter/material.dart';

import '../models/detection_state.dart';

/// Says what the impact detector is doing, and how much it has seen.
///
/// The panel exists because "no impact detected" and "nothing is watching" look
/// identical from the outside, and on a safety tool that difference is the whole
/// point. So the state is stated in words, given a glyph, and explained - never
/// left to a single indicator dot that means nothing to a driver.
///
/// When the accelerometer is unavailable, [accelerometerError] replaces the
/// normal copy entirely: at that moment the feature is not working, and
/// continuing to say "watching" would be a lie. What it then says is the
/// panel's own line, not the sensor's wording - that message names the failed
/// sensor and is shown on the accelerometer card below, in the place the
/// reading it replaces would have been. Saying it here as well printed the
/// same sentence twice and left this line doing no work of its own.
class DetectionStatusPanel extends StatelessWidget {
  /// The detector's state.
  ///
  /// Ignored when [accelerometerError] is set: a detector that cannot read its
  /// sensor is not meaningfully in any of these states.
  const DetectionStatusPanel({
    super.key,
    required this.state,
    required this.impactCount,
    required this.accelerometerError,
  });

  /// What the detector is doing right now.
  final DetectionState state;

  /// How many impacts have been accepted since monitoring began.
  final int impactCount;

  /// Why detection is impossible, or null when it is possible.
  final String? accelerometerError;

  /// What the panel states when detection cannot run at all.
  ///
  /// Deliberately not the adapter's message: this line's job is to say what
  /// the failure means for the driver - nothing is watching - and to point at
  /// the card that names the cause. See the class comment.
  static const String _unavailableExplanation =
      'Detection is not running on this device, so no impact would be noticed. '
      'The accelerometer reading below says why.';

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool hasError = accelerometerError != null;
    final bool isRunning = state.isRunning;

    final _PanelColors panel = hasError
        ? _PanelColors(
            background: colors.errorContainer,
            foreground: colors.onErrorContainer,
          )
        : isRunning
        ? _PanelColors(
            background: colors.primaryContainer,
            foreground: colors.onPrimaryContainer,
          )
        : _PanelColors(
            background: colors.surfaceContainerHighest,
            foreground: colors.onSurfaceVariant,
          );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: panel.background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                hasError ? Icons.sensors_off_outlined : _iconFor(state),
                size: 22,
                color: panel.foreground,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  hasError ? 'Cannot detect' : state.label,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: panel.foreground,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _CountPill(count: impactCount, foreground: panel.foreground),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            hasError ? _unavailableExplanation : state.explanation,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: panel.foreground,
            ),
          ),
        ],
      ),
    );
  }

  /// The glyph for a working detector state.
  ///
  /// A function rather than a getter on the enum, because the icon is a
  /// presentation choice and `DetectionState` is a model the detector also uses
  /// with no Flutter dependency of its own... which it has anyway, but the split
  /// keeps the enum free of `IconData`.
  static IconData _iconFor(DetectionState state) => switch (state) {
    DetectionState.stopped => Icons.pause_circle_outline,
    DetectionState.monitoring => Icons.sensors_outlined,
    DetectionState.freeFall => Icons.arrow_downward,
    DetectionState.cooldown => Icons.crisis_alert_outlined,
  };
}

/// The container and on-container colour for the panel.
class _PanelColors {
  const _PanelColors({required this.background, required this.foreground});

  final Color background;
  final Color foreground;
}

/// A small pill showing the running impact count.
class _CountPill extends StatelessWidget {
  const _CountPill({required this.count, required this.foreground});

  final int count;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    // Singular and plural spelled out rather than "impact(s)": this is read by
    // a person after a crash, and "1 impacts" would undermine the whole screen.
    final String label = count == 1 ? '1 impact' : '$count impacts';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: foreground),
      ),
    );
  }
}
