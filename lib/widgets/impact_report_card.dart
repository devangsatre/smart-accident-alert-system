import 'package:flutter/material.dart';

import '../models/detected_impact.dart';
import '../utils/app_config.dart';
import 'false_positive_panel.dart';
import 'info_card.dart';
import 'severity_badge.dart';

/// The full record of one detected impact.
///
/// Everything a report would eventually carry is shown, in the backend's
/// vocabulary: the magnitude and the severity band it produced, the free-fall
/// flag, the two GPS speeds, the coordinates, and the raw rotation reading.
/// Showing it all is not decoration - the point of this screen is that a driver
/// can see exactly what the app believes happened, and check it, before any of
/// it is ever sent anywhere.
///
/// A closing note states plainly that this card has sent nothing. That sentence
/// is the most important one on the card: it is what keeps a testing screen from
/// looking like a dispatcher.
///
/// The wording is careful not to claim the screen *cannot* send - since the
/// reporting phase it can, through the separate panel below - only that this
/// record has not been sent anywhere by being recorded.
class ImpactReportCard extends StatelessWidget {
  /// The impact to describe.
  const ImpactReportCard({super.key, required this.impact, this.onClear});

  /// The record, as the detection service last enriched it.
  final DetectedImpact impact;

  /// Clears the record from the screen, when the caller offers that.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'Last impact',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            SeverityBadge(severity: impact.severity),
          ],
        ),
        const SizedBox(height: 12),

        InfoCard(
          title: 'What the sensors recorded',
          icon: Icons.sensors_outlined,
          rows: <InfoRow>[
            InfoRow(
              label: 'Impact magnitude',
              value:
                  '${impact.formattedMagnitudeG} '
                  '(LOW under ${_g(AppConfig.mediumImpactThresholdG)}, HIGH at '
                  '${_g(AppConfig.highImpactThresholdG)})',
            ),
            InfoRow(label: 'Detected', value: _formatTime(impact.detectedAt)),
            InfoRow(
              label: 'Free-fall before impact',
              value: impact.freeFallDetected
                  ? 'Yes - below ${_g(AppConfig.freeFallThresholdG)} for '
                        '${AppConfig.freeFallMinimumDuration.inMilliseconds} ms '
                        'before the spike'
                  : 'No free-fall was detected before the spike',
            ),
            InfoRow(
              label: 'Gyroscope',
              value: impact.gyroscope == null
                  ? 'No rotation reading had arrived'
                  : '${impact.gyroscope!.formattedMagnitudeDegreesPerSec} '
                        '(x, y, z: '
                        '${impact.gyroscope!.formattedAxesRadPerSec} rad/s)',
            ),
          ],
        ),

        const SizedBox(height: 12),

        InfoCard(
          title: 'Location at the time',
          icon: Icons.location_on_outlined,
          rows: _locationRows(),
        ),

        const SizedBox(height: 12),

        FalsePositivePanel(
          assessment: impact.falsePositive,
          speedContextKnown: impact.hasSpeedContext,
        ),

        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                Icons.lock_outline,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Nothing has been sent for this record. Detecting and '
                  'recording sends nothing; the alert, the "Are you OK?" prompt '
                  'and the ambulance call are raised by the server, and only '
                  'when you report the accident from the panel below.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),

        if (onClear != null) ...<Widget>[
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: onClear,
            icon: const Icon(Icons.clear_all),
            label: const Text('Clear this record'),
          ),
        ],
      ],
    );
  }

  /// The GPS facts, with an explicit "unknown" for each one that is missing.
  ///
  /// Each missing value is named as unknown rather than hidden, because a
  /// driver reading this after a crash needs to know which checks were actually
  /// applied - a blank line would read as a zero.
  List<InfoRow> _locationRows() {
    final String? preSpeed = _speedText(impact.preImpactSpeedKmh);
    final String? postSpeed = _speedText(impact.postImpactSpeedKmh);

    return <InfoRow>[
      InfoRow(
        label: 'Coordinates',
        value: impact.hasLocation
            ? impact.location!.formattedCoordinates
            : 'No GPS fix was available',
        selectable: impact.hasLocation,
      ),
      if (impact.hasLocation)
        InfoRow(
          label: 'Maps link',
          value: impact.location!.mapsUrl,
          selectable: true,
        ),
      InfoRow(
        label: 'Speed before impact',
        value: preSpeed ?? 'Unknown - no GPS speed was available',
      ),
      InfoRow(
        label: 'Speed after impact',
        value:
            postSpeed ??
            'Unknown yet - the after-impact reading has not arrived or could '
                'not be taken',
      ),
    ];
  }

  /// `45.5 km/h`, or null when the speed was never measured.
  String? _speedText(double? speedKmh) =>
      speedKmh == null ? null : '${speedKmh.toStringAsFixed(1)} km/h';

  /// `5G` for a whole number of G, `2.5G` otherwise.
  ///
  /// Keeps the inline threshold references readable: "LOW under 5G" rather than
  /// "LOW under 5.0G".
  static String _g(double value) {
    final String text = value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
    return '${text}G';
  }

  /// `17:04:32` - hand-formatted to avoid pulling in `intl` for one line,
  /// matching how the location card and home screen render timestamps.
  static String _formatTime(DateTime value) {
    final String hour = value.hour.toString().padLeft(2, '0');
    final String minute = value.minute.toString().padLeft(2, '0');
    final String second = value.second.toString().padLeft(2, '0');
    return '$hour:$minute:$second';
  }
}
