import 'package:flutter/material.dart';

import '../models/accident_severity.dart';
import '../sensors/impact_simulator.dart';

/// Buttons that feed the detector synthetic readings.
///
/// The screen cannot be tested honestly without these. A driver will not crash
/// to check that detection works, and a developer on a desk cannot produce a
/// controlled 15 G spike by hand - so without a way to inject a known shape, the
/// detector's thresholds, free-fall latch and cooldown would all be unverified
/// on real hardware.
///
/// The readings go through the identical path a real sensor reading takes. The
/// only synthetic thing is the numbers, which is stated on the panel: a test
/// button that quietly bypassed the thresholds would prove nothing.
class DetectionTestPanel extends StatelessWidget {
  /// [isEnabled] is false while monitoring is stopped, because a stopped
  /// detector ignores every sample - pressing a button would appear to do
  /// nothing, which reads as a bug rather than as the intended guard.
  const DetectionTestPanel({
    super.key,
    required this.isEnabled,
    required this.onSimulateImpact,
    required this.onSimulateDrop,
  });

  /// Whether monitoring is running, and so whether the buttons can do anything.
  final bool isEnabled;

  /// Feeds an impact of the given severity, with no free-fall before it.
  final ValueChanged<AccidentSeverity> onSimulateImpact;

  /// Feeds a sustained free-fall followed by an impact of the given severity.
  final ValueChanged<AccidentSeverity> onSimulateDrop;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.science_outlined,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Test the detector',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Sends the detector readings shaped like a real impact, so you can '
            'check it works without crashing a car. They run through the same '
            'thresholds, free-fall timing and cooldown as the real sensors, and '
            'nothing leaves the phone.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),

          Text(
            'Impact only',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: AccidentSeverity.values
                .map(
                  (AccidentSeverity severity) => OutlinedButton(
                    onPressed: isEnabled
                        ? () => onSimulateImpact(severity)
                        : null,
                    child: Text(
                      'Simulate ${severity.label.toLowerCase()} '
                      'impact',
                    ),
                  ),
                )
                .toList(growable: false),
          ),

          const SizedBox(height: 18),

          Text(
            'Dropped phone',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'A free-fall first, then the spike - the shape the checks exist to '
            'catch. At '
            '${ImpactSimulator.magnitudeGFor(AccidentSeverity.low).toStringAsFixed(1)}G'
            ' the fall alone is enough to reach the suspicion threshold.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: isEnabled
                ? () => onSimulateDrop(AccidentSeverity.low)
                : null,
            icon: const Icon(Icons.arrow_downward),
            label: const Text('Simulate a dropped phone'),
          ),
        ],
      ),
    );
  }
}
