import 'package:flutter/material.dart';

import '../controllers/accident_alert_controller.dart';
import '../models/accident_alert_result.dart';
import '../models/detected_impact.dart';
import 'severity_badge.dart';

/// The one place the app can send an accident to the backend.
///
/// Everything about this panel is shaped by the fact that pressing its button
/// can dispatch an ambulance, and that the outcome of doing so is not always
/// knowable. So it behaves differently from every other button in the app:
///
/// * It offers the send **once**. Once an accident has been reported it does not
///   offer it again, and there is no retry control - not even after a failure
///   that changed nothing, because offering one here would eventually offer one
///   after an unknown outcome, and that is the duplicate ambulance call
///   `AccidentAlertPanel`'s contract forbids. See `AccidentAlertController`.
/// * It says what will happen before it happens, in plain words, on a screen a
///   driver may be reading in a hurry.
/// * It reports an unknown outcome as exactly that - not as success and not as
///   failure - and tells the driver what to do about it.
///
/// The panel reads its state from [controller] and does not decide anything
/// itself; it renders what the controller and its trigger already determined.
class AccidentAlertPanel extends StatelessWidget {
  /// [controller] supplies the state and performs the send. [onClearAccident]
  /// clears the detected record from the screen once the driver has finished
  /// with it, when the caller offers that.
  const AccidentAlertPanel({
    super.key,
    required this.controller,
    this.onClearAccident,
  });

  /// The single-report controller.
  final AccidentAlertController controller;

  /// Clears the detection record, when the caller offers that.
  final VoidCallback? onClearAccident;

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
                Icons.emergency_share_outlined,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Report this accident',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Sending this tells the server about the crash. For a severe '
            'impact with nothing suspicious about it, the server sends the '
            'emergency alert - your contacts and an ambulance call - before it '
            'answers. It is sent once and never automatically repeated.',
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

  /// The state-dependent part: nothing to send, a send button, a spinner, or
  /// the outcome of the last attempt.
  List<Widget> _buildBody(BuildContext context) {
    final AccidentAlertResult? result = controller.lastResult;

    // An outcome outlives the accident record on purpose: the driver needs to
    // be able to read what happened, particularly the unknown case, without it
    // vanishing when the detection card is cleared.
    if (result != null) {
      return _buildOutcome(context, result);
    }

    if (controller.isSending) {
      return <Widget>[
        const Center(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: CircularProgressIndicator(),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Sending. Do not close the app.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ];
    }

    final DetectedImpact? pending = controller.trigger.pendingImpact;

    if (pending == null) {
      return <Widget>[
        Text(
          'No accident is waiting to be reported. This appears when the '
          'detector records an impact that has not been sent yet.',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ];
    }

    return _buildPending(context, pending);
  }

  /// The pending accident: what it was, why it may not be sendable, and the
  /// send button when it is.
  List<Widget> _buildPending(BuildContext context, DetectedImpact impact) {
    final ThemeData theme = Theme.of(context);
    final String? blocked = controller.blockingReason;
    final bool canReport = controller.canReport;

    return <Widget>[
      Row(
        children: <Widget>[
          Expanded(
            child: Text(
              '${impact.formattedMagnitudeG}, '
              '${impact.hasLocation ? 'position known' : 'no position'}',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          SeverityBadge(severity: impact.severity),
        ],
      ),
      if (blocked != null) ...<Widget>[
        const SizedBox(height: 12),
        _Note(
          icon: Icons.location_off_outlined,
          text: blocked,
          background: theme.colorScheme.errorContainer,
          foreground: theme.colorScheme.onErrorContainer,
        ),
      ],
      const SizedBox(height: 14),
      FilledButton.icon(
        onPressed: canReport ? controller.reportPendingAccident : null,
        icon: const Icon(Icons.send_outlined),
        label: const Text('Send this accident to the server'),
      ),
      if (onClearAccident != null) ...<Widget>[
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: onClearAccident,
          icon: const Icon(Icons.clear_all),
          label: const Text('Discard this accident without sending'),
        ),
      ],
    ];
  }

  /// The last attempt's outcome, worded so the unknown case is neither success
  /// nor failure.
  List<Widget> _buildOutcome(BuildContext context, AccidentAlertResult result) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    final (
      Color background,
      Color foreground,
      IconData icon,
    ) = switch (result.outcome) {
      // The alert is out: the strongest signal the panel can give.
      AccidentAlertOutcome.accepted when result.hasDispatchedAlert => (
        colors.errorContainer,
        colors.onErrorContainer,
        Icons.emergency_outlined,
      ),
      AccidentAlertOutcome.accepted => (
        colors.primaryContainer,
        colors.onPrimaryContainer,
        Icons.check_circle_outline,
      ),
      // Unknown: deliberately the same weight as a dispatched alert, because it
      // may be one.
      AccidentAlertOutcome.unknown => (
        colors.errorContainer,
        colors.onErrorContainer,
        Icons.help_outline,
      ),
      AccidentAlertOutcome.rejected => (
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
        Icons.block_outlined,
      ),
      AccidentAlertOutcome.notSent => (
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
        Icons.info_outline,
      ),
    };

    final String heading = switch (result.outcome) {
      AccidentAlertOutcome.accepted when result.hasDispatchedAlert =>
        'Emergency alert sent',
      AccidentAlertOutcome.accepted => 'Reported',
      AccidentAlertOutcome.unknown => 'Outcome unknown',
      AccidentAlertOutcome.rejected => 'Not reported',
      AccidentAlertOutcome.notSent => 'Nothing sent',
    };

    return <Widget>[
      _Note(
        icon: icon,
        text: result.summary,
        background: background,
        foreground: foreground,
        title: heading,
      ),
      if (result.isUnknown) ...<Widget>[
        const SizedBox(height: 10),
        Text(
          'No retry is offered here on purpose. Sending again could file a '
          'second accident and place a second ambulance call, so the app '
          'leaves the decision to you.',
          style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
        ),
      ],
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: controller.clearLastResult,
          icon: const Icon(Icons.done_all),
          label: const Text('Dismiss this message'),
        ),
      ),
    ];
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
