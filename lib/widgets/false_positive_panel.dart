import 'package:flutter/material.dart';

import '../models/false_positive_assessment.dart';
import '../utils/app_config.dart';

/// Shows the result of the false-accident checks for one impact.
///
/// The panel is worded carefully on purpose. A suspected false positive is not a
/// dismissed accident - the design keeps confirming and still alerts if nobody
/// answers - so the copy says what the app will do, not that it disbelieves the
/// crash. Presenting a suspicion as a cancellation would be the single most
/// dangerous wording choice on this screen.
///
/// Every signal that fired is listed, because a bare "suspicious" flag cannot be
/// argued with by the person best placed to judge it: the driver.
class FalsePositivePanel extends StatelessWidget {
  /// The verdict to display.
  const FalsePositivePanel({
    super.key,
    required this.assessment,
    required this.speedContextKnown,
  });

  /// The scored verdict, from the same scorer the backend uses.
  final FalsePositiveAssessment assessment;

  /// Whether both GPS speeds were available.
  ///
  /// When false, the two speed signals could not run. That is not the same as
  /// "the speeds were fine", and the panel says so rather than implying the
  /// crash was checked more thoroughly than it was.
  final bool speedContextKnown;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool suspected = assessment.suspected;

    final Color background = suspected
        ? colors.errorContainer
        : colors.surfaceContainerHighest;
    final Color foreground = suspected
        ? colors.onErrorContainer
        : colors.onSurfaceVariant;
    final Color titleColor = suspected
        ? colors.onErrorContainer
        : colors.onSurface;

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
              Icon(
                suspected ? Icons.help_outline : Icons.verified_outlined,
                size: 20,
                color: suspected ? foreground : colors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'False-accident checks',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
              ),
              Text(
                '${assessment.score}/${AppConfig.falsePositiveScoreThreshold}',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            suspected
                ? 'Looks like it may not be a crash'
                : 'Nothing suspicious found',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: titleColor,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          ..._buildSignals(context, foreground),
          const SizedBox(height: 10),
          Text(
            assessment.consequence,
            style: theme.textTheme.bodySmall?.copyWith(color: foreground),
          ),
          if (!speedContextKnown) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _speedUnavailableNote,
              style: theme.textTheme.bodySmall?.copyWith(color: foreground),
            ),
          ],
        ],
      ),
    );
  }

  /// One line per signal, or one line saying there were none.
  List<Widget> _buildSignals(BuildContext context, Color foreground) {
    final ThemeData theme = Theme.of(context);
    final TextStyle? style = theme.textTheme.bodySmall?.copyWith(
      color: foreground,
    );

    if (assessment.reasons.isEmpty) {
      return <Widget>[Text('No suspicious signals', style: style)];
    }

    return assessment.reasons
        .map(
          (String reason) => Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.circle, size: 6, color: foreground),
                const SizedBox(width: 8),
                Expanded(child: Text(reason, style: style)),
              ],
            ),
          ),
        )
        .toList(growable: false);
  }

  /// Why a speed check may not have run, stated as a fact about the device
  /// rather than as a passing grade for the impact.
  String get _speedUnavailableNote =>
      'A GPS speed was not available for both moments, so the two speed checks '
      'could not run. That is not a clean result - it means they were not '
      'applied.';
}
