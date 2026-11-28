import 'package:flutter/material.dart';

import '../controllers/accident_delivery_controller.dart';
import '../models/accident_delivery_status.dart';
import '../models/alert_delivery.dart';
import '../models/alert_delivery_outcome.dart';
import '../models/api_exception.dart';

/// What the backend actually did with the alert for one accident.
///
/// This panel answers the only question that matters once a crash has been
/// reported: *who has been told, and did it work?* The report response cannot be
/// trusted to describe that (ANALYSIS.md F1 - it can 500 after the alert has
/// gone out), so the panel reads `GET /api/accident/{id}/deliveries` instead and
/// shows one line per (channel, recipient) attempt.
///
/// It renders four distinct situations, and keeping them distinct is the point:
///
/// * nothing asked yet;
/// * a read in flight;
/// * a read that failed - the last good reading stays visible beside the error;
/// * a reading, which may itself be "nothing attempted yet" or a list of
///   attempts with their outcomes.
///
/// A channel that was skipped is never painted as a failure. Skipped means
/// nothing was attempted, for a reason the backend recorded - a disabled
/// channel or a contact with no address for it - and calling that a failure
/// would send a driver looking for a problem that does not exist.
class DeliveryStatusPanel extends StatelessWidget {
  const DeliveryStatusPanel({super.key, required this.controller});

  /// Supplies the state and performs the (repeatable) read.
  final AccidentDeliveryController controller;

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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.fact_check_outlined,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'What was delivered',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'The server records every attempt it makes for this accident - '
            'SMS, WhatsApp, email, calls - and whether each one worked. This '
            'reads that record. It changes nothing and can be refreshed as '
            'often as you like.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          ..._buildBody(context),
        ],
      ),
    );
  }

  List<Widget> _buildBody(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    if (controller.accidentId == null) {
      return <Widget>[
        Text(
          'Report an accident first. Once the server has an accident to talk '
          'about, its delivery record can be read here.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ];
    }

    final AccidentDeliveryStatus? status = controller.status;
    final ApiException? error = controller.error;

    return <Widget>[
      if (error != null) ...<Widget>[
        _Note(
          icon: Icons.cloud_off_outlined,
          title: 'Could not read the delivery record',
          text: status == null
              ? '${error.message} The record could not be read at all, so '
                    'nothing can be said about who has been told yet.'
              : '${error.message} The figures below are from the last '
                    'successful read and may be out of date.',
          background: theme.colorScheme.errorContainer,
          foreground: theme.colorScheme.onErrorContainer,
        ),
        const SizedBox(height: 12),
      ],
      if (status != null)
        ..._buildStatus(context, status)
      else if (controller.isLoading)
        const Center(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: CircularProgressIndicator(),
          ),
        )
      else
        Text(
          'Nothing has been read yet. Press refresh to ask the server who it '
          'has told about this accident.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      const SizedBox(height: 14),
      OutlinedButton.icon(
        onPressed: controller.isLoading ? null : controller.refresh,
        icon: const Icon(Icons.refresh),
        label: Text(
          controller.hasStatus ? 'Refresh the record' : 'Read the record',
        ),
      ),
    ];
  }

  List<Widget> _buildStatus(
    BuildContext context,
    AccidentDeliveryStatus status,
  ) {
    final ThemeData theme = Theme.of(context);

    if (!status.hasAttempts) {
      return <Widget>[
        _Note(
          icon: Icons.hourglass_empty,
          title: 'Nothing sent yet',
          text:
              'The server has recorded this accident but has not attempted to '
              'tell anyone about it yet. That is normal while it is still '
              'waiting to hear whether you are OK.',
          background: theme.colorScheme.surfaceContainerHighest,
          foreground: theme.colorScheme.onSurfaceVariant,
        ),
      ];
    }

    return <Widget>[
      _SummaryRow(status: status),
      if (status.hasFailures) ...<Widget>[
        const SizedBox(height: 12),
        _Note(
          icon: Icons.warning_amber_outlined,
          title: 'Some attempts were refused',
          text:
              'Not everyone could be reached on every channel. The reason is '
              'shown against each one below. If somebody close to you was not '
              'reached, call them directly.',
          background: theme.colorScheme.errorContainer,
          foreground: theme.colorScheme.onErrorContainer,
        ),
      ],
      const SizedBox(height: 12),
      for (final AlertDelivery delivery in status.deliveries) ...<Widget>[
        _DeliveryRow(delivery: delivery),
        if (delivery != status.deliveries.last) const SizedBox(height: 8),
      ],
    ];
  }
}

/// The four headline counts, as one line.
class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.status});

  final AccidentDeliveryStatus status;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    final List<String> parts = <String>[
      if (status.sentCount > 0) '${status.sentCount} sent',
      if (status.failedCount > 0) '${status.failedCount} failed',
      if (status.skippedCount > 0) '${status.skippedCount} skipped',
    ];

    return Text(
      parts.isEmpty ? 'No attempts recorded' : parts.join('  ·  '),
      style: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: FontWeight.w700,
        color: theme.colorScheme.onSurface,
      ),
    );
  }
}

/// One delivery attempt: channel, recipient, outcome and the provider's reason.
class _DeliveryRow extends StatelessWidget {
  const _DeliveryRow({required this.delivery});

  final AlertDelivery delivery;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    final (Color foreground, Color background) = switch (delivery.outcome) {
      AlertDeliveryOutcome.sent => (
        colors.onPrimaryContainer,
        colors.primaryContainer,
      ),
      AlertDeliveryOutcome.failed => (
        colors.onErrorContainer,
        colors.errorContainer,
      ),
      AlertDeliveryOutcome.skipped => (colors.onSurfaceVariant, colors.surface),
    };

    final String? detail = delivery.detail;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                delivery.channel.glyph,
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  delivery.channel.label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              _OutcomeChip(outcome: delivery.outcome, foreground: foreground),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            delivery.recipient,
            style: theme.textTheme.bodySmall?.copyWith(color: foreground),
          ),
          if (detail != null) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              detail,
              style: theme.textTheme.bodySmall?.copyWith(
                color: foreground,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The outcome word, spelled the same as the backend's.
class _OutcomeChip extends StatelessWidget {
  const _OutcomeChip({required this.outcome, required this.foreground});

  final AlertDeliveryOutcome outcome;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Text(
      outcome.label,
      style: Theme.of(context).textTheme.labelMedium
          ?.copyWith(color: foreground, fontWeight: FontWeight.w700),
    );
  }
}

/// A tinted block of explanatory text with a glyph and an optional heading.
class _Note extends StatelessWidget {
  const _Note({
    required this.icon,
    required this.text,
    required this.background,
    required this.foreground,
    this.title,
  });

  final IconData icon;
  final String text;
  final Color background;
  final Color foreground;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String? heading = title;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: foreground),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (heading != null) ...<Widget>[
                  Text(
                    heading,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Text(
                  text,
                  style: theme.textTheme.bodySmall?.copyWith(color: foreground),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
