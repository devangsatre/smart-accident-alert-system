import 'package:flutter/material.dart';

import '../models/location_sample.dart';
import '../utils/app_config.dart';
import 'info_card.dart';

/// Shows the current position, or why there is not one.
///
/// Three cases share this card because the driver sees them as the same
/// question answered three ways: here is where you are; we tried and failed;
/// we have not been asked yet. Keeping them together means the screen has one
/// place to change rather than three that can drift.
///
/// Every coordinate is rendered with six decimal places via
/// [LocationSample.formattedCoordinates] - roughly 0.1 m, well below GPS
/// accuracy, and it matches what the backend stores, so what the driver reads
/// here is what an alert would carry.
class LocationFixCard extends StatelessWidget {
  const LocationFixCard({
    super.key,
    required this.fix,
    required this.errorMessage,
    required this.isTracking,
    required this.onToggleTracking,
    required this.onRetry,
  });

  /// The most recent fix, or null when none has been taken.
  final LocationSample? fix;

  /// Why the last attempt failed, or null when it did not.
  final String? errorMessage;

  /// Whether the periodic refresh is running.
  final bool isTracking;

  /// Starts or stops the periodic refresh.
  final VoidCallback onToggleTracking;

  /// Takes a single fresh fix.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final LocationSample? currentFix = fix;
    final String? currentError = errorMessage;

    // The failure is checked before the fix, not after: "Keep updating" takes
    // a new fix every few seconds, so once a fix has succeeded any later
    // failure has to be visible. Showing the previous coordinates while the
    // newest attempt failed would read as "this is where you are now", which
    // in an emergency is worse than saying the position is unknown.
    if (currentError != null) {
      return _buildFailure(context, currentError, currentFix);
    }

    if (currentFix == null) {
      return _buildWaiting(context);
    }

    return _buildFix(context, currentFix);
  }

  Widget _buildWaiting(BuildContext context) {
    // The button is part of this state rather than left to the copy: without
    // it there is no way out of "not read yet", and the text below tells the
    // driver to tap something that would not exist.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        InfoCard(
          title: 'Position',
          icon: Icons.location_searching_outlined,
          rows: <InfoRow>[
            InfoRow(
              label: 'Status',
              value: 'No position has been read yet on this device.',
            ),
            InfoRow(
              label: 'Next step',
              value:
                  'Tap "Take position" to read your coordinates. They stay on '
                  'the phone until an accident needs them.',
            ),
          ],
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.my_location_outlined),
          label: const Text('Take position'),
        ),
      ],
    );
  }

  /// Explains a failure, and names the last good fix when there was one.
  ///
  /// [lastFix] is kept so the driver is not left with nothing: the coordinates
  /// are still worth reading out, they are just not known to be current.
  Widget _buildFailure(
    BuildContext context,
    String message,
    LocationSample? lastFix,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        InfoCard(
          title: 'No position',
          icon: Icons.location_off_outlined,
          rows: <InfoRow>[
            InfoRow(label: 'Reason', value: message),
            if (lastFix != null)
              InfoRow(
                label: 'Last known position',
                value:
                    '${lastFix.formattedCoordinates} '
                    '(recorded ${_formatTime(lastFix.capturedAt)})',
                selectable: true,
              ),
          ],
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.my_location_outlined),
          label: const Text('Take position'),
        ),
      ],
    );
  }

  Widget _buildFix(BuildContext context, LocationSample currentFix) {
    // A poor fix is worth calling out: the coordinates are still shown,
    // because they are better than nothing in an emergency, but the driver
    // should not read 6 decimal places as meaning 6-decimal accuracy.
    final String accuracyText = currentFix.accuracyMeters == null
        ? 'Not reported by this device'
        : '${currentFix.accuracyMeters!.toStringAsFixed(0)} m'
              '${currentFix.isLowAccuracy ? ' - poor, treat as approximate' : ''}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        InfoCard(
          title: 'Current position',
          icon: Icons.location_on_outlined,
          rows: <InfoRow>[
            InfoRow(
              label: 'Coordinates',
              value: currentFix.formattedCoordinates,
              // Selectable so the driver can read them out or send them, which
              // is what someone on the phone with an ambulance would do.
              selectable: true,
            ),
            InfoRow(label: 'Accuracy', value: accuracyText),
            InfoRow(
              label: 'Recorded',
              value: _formatTime(currentFix.capturedAt),
            ),
            InfoRow(
              label: 'Speed',
              value: currentFix.speedKmh == null
                  ? 'Not reported by this device'
                  : '${currentFix.speedKmh!.toStringAsFixed(1)} km/h',
            ),
            InfoRow(
              label: 'Maps link',
              value: currentFix.mapsUrl,
              selectable: true,
            ),
          ],
        ),

        const SizedBox(height: 20),

        // On by default only when the driver turns it on: continuous GPS is a
        // real battery cost, and the accident path already keeps the last fix
        // warm without it.
        SwitchListTile(
          value: isTracking,
          onChanged: (_) => onToggleTracking(),
          title: const Text('Keep updating'),
          subtitle: Text(
            'Reads a new position every '
            '${AppConfig.locationRefreshInterval.inSeconds} seconds.',
          ),
          contentPadding: EdgeInsets.zero,
        ),

        const SizedBox(height: 8),

        OutlinedButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: const Text('Take position again'),
        ),
      ],
    );
  }

  /// `17:04:32` - hand-formatted to avoid pulling in `intl` for one line,
  /// matching how the home screen renders timestamps.
  static String _formatTime(DateTime value) {
    final String hour = value.hour.toString().padLeft(2, '0');
    final String minute = value.minute.toString().padLeft(2, '0');
    final String second = value.second.toString().padLeft(2, '0');
    return '$hour:$minute:$second';
  }
}
