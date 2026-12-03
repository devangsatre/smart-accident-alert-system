import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../models/accident_history_entry.dart';
import '../models/accident_status.dart';
import '../utils/date_time_format.dart';
import '../widgets/accident_location_map.dart';
import '../widgets/accident_status_chip.dart';
import '../widgets/info_card.dart';
import '../widgets/severity_badge.dart';

/// Everything the backend knows about one past accident.
///
/// Every row here comes from [entry], which the history screen already
/// fetched - this screen makes no network calls. That is deliberate: the list
/// endpoint returns the full `AccidentResponse` for every row, so asking again
/// for the same values would only create a second chance for the two to
/// disagree, and a detail page that fails to load after the row was already
/// visible is a worse experience than no second call at all.
///
/// **Nothing is fabricated.** A field the backend left null is left out
/// entirely rather than shown as "Unknown", "0", or today's date. When the
/// coordinates are present the map is offered, because a crash location is the
/// one thing here a driver may actually need to show someone; when they are
/// not, there is no map pointing nowhere.
class AccidentDetailScreen extends StatelessWidget {
  /// Creates the detail page for [entry].
  const AccidentDetailScreen({
    super.key,
    required this.entry,
    this.tileProvider,
  });

  /// The accident to display.
  final AccidentHistoryEntry entry;

  /// Loads the map's base tiles. Null in the app, which means real network
  /// tiles; a widget test passes an offline provider.
  final TileProvider? tileProvider;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        // The default leading arrow pops back to the history list, which was
        // itself pushed from the dashboard - so back always leads home.
        title: Text('Accident #${entry.id}'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: <Widget>[
            _buildSummary(theme),
            const SizedBox(height: 20),
            _buildWhen(),
            const SizedBox(height: 16),
            _buildImpact(),
            const SizedBox(height: 16),
            _buildLocation(theme),
            const SizedBox(height: 16),
            _buildOutcome(),
            if (entry.notes != null) ...<Widget>[
              const SizedBox(height: 16),
              InfoCard(
                title: 'Note from the system',
                icon: Icons.sticky_note_2_outlined,
                rows: <InfoRow>[InfoRow(label: 'Note', value: entry.notes!)],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// The headline: when it happened, and the two badges that summarise it.
  Widget _buildSummary(ThemeData theme) {
    final DateTime? detectedAt = entry.detectedAt;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          detectedAt == null
              ? 'Time not recorded'
              : DateTimeFormat.dateAndTime(detectedAt),
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            if (entry.severity != null)
              SeverityBadge(severity: entry.severity!),
            if (entry.status != null) AccidentStatusChip(status: entry.status!),
          ],
        ),
        if (entry.status != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            entry.status!.explanation,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  /// Timestamps, each shown only when the backend supplied it.
  Widget _buildWhen() {
    final List<InfoRow> rows = <InfoRow>[];

    final DateTime? detectedAt = entry.detectedAt;
    if (detectedAt != null) {
      rows.add(
        InfoRow(
          label: 'Detected',
          value: DateTimeFormat.dateAndTime(detectedAt),
        ),
      );
    }

    final DateTime? resolvedAt = entry.resolvedAt;
    if (resolvedAt != null) {
      rows.add(
        InfoRow(
          label: 'Resolved',
          value: DateTimeFormat.dateAndTime(resolvedAt),
        ),
      );

      if (detectedAt != null) {
        rows.add(
          InfoRow(
            label: 'Time to resolve',
            value: DateTimeFormat.duration(resolvedAt.difference(detectedAt)),
          ),
        );
      }
    }

    final DateTime? alertSentAt = entry.alertSentAt;
    if (alertSentAt != null) {
      rows.add(
        InfoRow(
          label: 'Alert sent',
          value: DateTimeFormat.dateAndTime(alertSentAt),
        ),
      );
    }

    // Every timestamp was missing. Say so once rather than showing an empty
    // card, and never substitute the current time.
    if (rows.isEmpty) {
      return const InfoCard(
        title: 'When',
        icon: Icons.schedule_outlined,
        rows: <InfoRow>[
          InfoRow(label: 'Recorded', value: 'The server recorded no time.'),
        ],
      );
    }

    return InfoCard(title: 'When', icon: Icons.schedule_outlined, rows: rows);
  }

  /// Severity and impact magnitude.
  Widget _buildImpact() {
    final List<InfoRow> rows = <InfoRow>[];

    if (entry.severity != null) {
      rows.add(
        InfoRow(
          label: 'Severity',
          value: '${entry.severity!.label}. ${entry.severity!.explanation}',
        ),
      );
    }

    final String? magnitude = entry.formattedMagnitudeG;
    if (magnitude != null) {
      rows.add(InfoRow(label: 'Impact magnitude', value: magnitude));
    }

    if (rows.isEmpty) {
      return const InfoCard(
        title: 'Impact',
        icon: Icons.speed_outlined,
        rows: <InfoRow>[
          InfoRow(
            label: 'Impact',
            value: 'The server recorded no severity or magnitude.',
          ),
        ],
      );
    }

    return InfoCard(title: 'Impact', icon: Icons.speed_outlined, rows: rows);
  }

  /// Where it happened: the address, the coordinates, and the map when both
  /// halves of the position are present.
  Widget _buildLocation(ThemeData theme) {
    final String? address = entry.locationAddress;
    final String? coordinates = entry.formattedCoordinates;

    if (!entry.hasCoordinates) {
      // No position was recorded, so there is nothing to map. An address on its
      // own is still worth showing; coordinates invented from it would not be.
      return InfoCard(
        title: 'Location',
        icon: Icons.place_outlined,
        rows: <InfoRow>[
          if (address != null) InfoRow(label: 'Address', value: address),
          const InfoRow(
            label: 'Coordinates',
            value: 'The server recorded no coordinates for this accident.',
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        InfoCard(
          title: 'Location',
          icon: Icons.place_outlined,
          rows: <InfoRow>[
            if (address != null) InfoRow(label: 'Address', value: address),
            if (coordinates != null)
              InfoRow(
                label: 'Coordinates',
                value: coordinates,
                selectable: true,
              ),
          ],
        ),
        const SizedBox(height: 12),
        // No `caption` overlay: the address is the row directly above this
        // map, and drawing it twice on one screen reads as a rendering fault
        // rather than as emphasis.
        AccidentLocationMap(
          latitude: entry.latitude!,
          longitude: entry.longitude!,
          tileProvider: tileProvider,
        ),
        const SizedBox(height: 8),
        Text(
          'This is where the app recorded the accident. Pan and zoom to see '
          'the surrounding streets.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  /// How the backend resolved it.
  Widget _buildOutcome() {
    final AccidentStatus? status = entry.status;
    final List<InfoRow> rows = <InfoRow>[
      InfoRow(
        label: 'Status',
        value: status == null
            ? 'The server reported a status this app does not recognise.'
            : status.label,
      ),
      InfoRow(
        label: 'Emergency alert dispatched',
        value: entry.alertSent ? 'Yes' : 'No',
      ),
      InfoRow(
        label: 'Driver responded',
        value: entry.driverResponded ? 'Yes' : 'No',
      ),
    ];

    final int? attempts = entry.confirmationAttempts;
    final int? maxAttempts = entry.maxConfirmationAttempts;
    if (attempts != null) {
      rows.add(
        InfoRow(
          label: 'Confirmation prompts',
          value: maxAttempts == null
              ? '$attempts recorded'
              : '$attempts of $maxAttempts',
        ),
      );
    }

    if (entry.falsePositiveSuspected) {
      rows.add(
        InfoRow(
          label: 'Possible false positive',
          value:
              entry.falsePositiveReason ??
              'The server suspected this impact may not have been a crash.',
        ),
      );
    }

    return InfoCard(
      title: 'Outcome',
      icon: Icons.verified_outlined,
      rows: rows,
    );
  }
}
