import 'package:flutter/material.dart';

import '../models/accident_history_entry.dart';
import '../utils/date_time_format.dart';
import 'accident_status_chip.dart';
import 'severity_badge.dart';

/// One accident in the history list.
///
/// Shows only what the backend actually sent. A field the server left null is
/// omitted from the card rather than rendered as a placeholder: "Impact not
/// recorded" on every row would be noise, and "0.00 G" would be a lie. The one
/// line that is always present is the timestamp, because a row with no time is
/// not a usable history entry - and when even that is missing the card says so
/// in words instead of inventing a time.
///
/// The whole card is one tap target, so the driver does not have to hit a small
/// chevron; [onTap] opens the detail screen.
class AccidentHistoryCard extends StatelessWidget {
  /// Creates a card for [entry].
  const AccidentHistoryCard({
    super.key,
    required this.entry,
    required this.onTap,
  });

  /// The row to render. Values are shown exactly as parsed.
  final AccidentHistoryEntry entry;

  /// Opens the detail screen for this accident.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      color: theme.colorScheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.car_crash_outlined,
                    size: 22,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _headline(),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // `Wrap` rather than `Row`: two badges plus a long status label
              // ("You said you were OK") overflow a narrow phone in a fixed
              // Row, and this card must not clip its own text.
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  if (entry.severity != null)
                    SeverityBadge(severity: entry.severity!),
                  if (entry.status != null)
                    AccidentStatusChip(status: entry.status!),
                ],
              ),

              ..._buildFacts(theme),
            ],
          ),
        ),
      ),
    );
  }

  /// The card's title: the date when one was recorded, otherwise a plain
  /// statement that it was not.
  String _headline() {
    final DateTime? detectedAt = entry.detectedAt;

    if (detectedAt == null) {
      return 'Accident #${entry.id} - time not recorded';
    }

    return DateTimeFormat.dateAndTime(detectedAt);
  }

  /// The fact lines, each present only when the backend supplied the value.
  List<Widget> _buildFacts(ThemeData theme) {
    final List<Widget> facts = <Widget>[];

    final String? magnitude = entry.formattedMagnitudeG;
    if (magnitude != null) {
      facts.add(_fact(theme, Icons.speed_outlined, 'Impact $magnitude'));
    }

    final String? address = entry.locationAddress;
    if (address != null) {
      facts.add(_fact(theme, Icons.place_outlined, address));
    } else {
      // Coordinates without an address still say *where*, which is the whole
      // point of the line; an address is a convenience on top of them.
      final String? coordinates = entry.formattedCoordinates;
      if (coordinates != null) {
        facts.add(_fact(theme, Icons.place_outlined, coordinates));
      }
    }

    return facts;
  }

  Widget _fact(ThemeData theme, IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
