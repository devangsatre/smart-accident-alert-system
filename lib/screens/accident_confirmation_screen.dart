import 'package:flutter/material.dart';

import '../controllers/accident_confirmation_controller.dart';
import '../models/confirmation_outcome.dart';
import '../models/detected_impact.dart';
import '../sensors/alert_audio.dart';

/// The "Are you OK?" screen: the question, the countdown, and two buttons.
///
/// This is the screen Phase 5.2 was missing. It is deliberately unlike every
/// other screen in the app:
///
/// * **It cannot be swiped away while asking.** The countdown expiring is a real
///   outcome - the alert goes out - so the driver has to answer rather than
///   escape. A [PopScope] refuses the gesture and the system back button; the
///   only ways out while asking are the two buttons.
/// * **It is a screen, not a dialog.** A dialog can be dismissed by tapping
///   outside it, which on this question means "no answer" won by accident.
/// * **It says what each button does.** NEED HELP calls an ambulance; I'M OK
///   cancels that. A driver in shock should not have to infer either.
/// * **A test run is labelled as one.** The banner is unmissable and the copy
///   says nothing will be sent, so a rehearsal can never be mistaken for a real
///   emergency by the person holding the phone.
///
/// It reads everything from [controller] and decides nothing itself, which is
/// what keeps the duplicate-answer guard in one place.
class AccidentConfirmationScreen extends StatelessWidget {
  /// [controller] drives the flow. [onFinished] is called when the outcome has
  /// been dismissed, so the caller can remove the screen.
  const AccidentConfirmationScreen({
    super.key,
    required this.controller,
    required this.onFinished,
  });

  /// The flow this screen is showing.
  final AccidentConfirmationController controller;

  /// Called when the driver dismisses a finished flow.
  final VoidCallback onFinished;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? child) {
        return PopScope(
          // The question cannot be escaped while it is being asked, only
          // answered. Once it is resolved, back is allowed again.
          canPop: !controller.isAsking && !controller.isSubmitting,
          child: Scaffold(
            backgroundColor: theme.colorScheme.errorContainer,
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _buildBody(context),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// The screen's content, ordered so the question is read first.
  List<Widget> _buildBody(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final DetectedImpact? impact = controller.impact;

    return <Widget>[
      if (controller.isSimulated) ...<Widget>[
        const _SimulationBanner(),
        const SizedBox(height: 20),
      ],

      Icon(
        Icons.health_and_safety_outlined,
        size: 56,
        color: colors.onErrorContainer,
      ),
      const SizedBox(height: 16),

      Text(
        AlertAudio.prompt,
        textAlign: TextAlign.center,
        style: theme.textTheme.displaySmall?.copyWith(
          color: colors.onErrorContainer,
          fontWeight: FontWeight.w800,
        ),
      ),

      if (impact != null) ...<Widget>[
        const SizedBox(height: 10),
        Text(
          '${impact.severity.label} impact detected, '
          '${impact.formattedMagnitudeG}',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onErrorContainer,
          ),
        ),
      ],

      const SizedBox(height: 28),

      if (controller.isAsking)
        _CountdownRing(
          seconds: controller.remainingSeconds,
          fraction: controller.remainingFraction,
        ),

      if (controller.isSubmitting)
        const Center(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: CircularProgressIndicator(),
          ),
        ),

      const SizedBox(height: 24),

      if (controller.isAsking) ..._buildAnswerButtons(context),
      if (controller.isResolved) ..._buildOutcome(context),
    ];
  }

  /// The two answers. Both are disabled while sending - see the controller.
  List<Widget> _buildAnswerButtons(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return <Widget>[
      // NEED HELP first and largest: a driver who has just crashed is more
      // likely to reach for the nearer, brighter button, and the safe default
      // is the one that gets help.
      FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: colors.error,
          foregroundColor: colors.onError,
          minimumSize: const Size.fromHeight(64),
          textStyle: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        onPressed: controller.confirmNeedHelp,
        icon: const Icon(Icons.sos_outlined, size: 26),
        label: const Text('NEED HELP'),
      ),

      const SizedBox(height: 10),
      Text(
        'Sends the accident to the server. For a serious crash your contacts '
        'are alerted and an ambulance call is placed. Use it if you are not '
        'sure - you can still say you are OK in the next few seconds.',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onErrorContainer,
        ),
      ),

      const SizedBox(height: 22),

      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.onErrorContainer,
          side: BorderSide(color: colors.onErrorContainer, width: 2),
          minimumSize: const Size.fromHeight(64),
          textStyle: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        onPressed: controller.confirmOk,
        icon: const Icon(Icons.check_circle_outline, size: 26),
        label: const Text("I'M OK"),
      ),

      const SizedBox(height: 10),
      Text(
        'Cancels the alert before anything is sent. No report is filed and no '
        'ambulance is called.',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onErrorContainer,
        ),
      ),
    ];
  }

  /// What happened, after an answer or an expiry.
  List<Widget> _buildOutcome(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final ConfirmationOutcome? outcome = controller.outcome;

    if (outcome == null) {
      return const <Widget>[];
    }

    final IconData icon = outcome.wasCancelledByDriver
        ? Icons.check_circle_outline
        : outcome.isOutcomeUnknown
        ? Icons.help_outline
        : Icons.emergency_outlined;

    return <Widget>[
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 22, color: colors.onSurface),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _outcomeHeading(outcome),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(outcome.summary, style: theme.textTheme.bodyMedium),
            if (outcome.isOutcomeUnknown) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                'Nothing is retried from here on purpose: sending again could '
                'file a second accident and place a second ambulance call.',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
          ],
        ),
      ),

      const SizedBox(height: 20),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
        onPressed: () {
          controller.dismiss();
          onFinished();
        },
        child: const Text('Done'),
      ),
    ];
  }

  /// A short heading matching the outcome, so the box is scannable.
  String _outcomeHeading(ConfirmationOutcome outcome) {
    if (outcome.isSimulated) {
      return 'Test complete - nothing was sent';
    }
    if (outcome.wasCancelledByDriver) {
      return 'Cancelled - no alert sent';
    }
    if (outcome.hasDispatchedAlert) {
      return 'Emergency alert sent';
    }
    if (outcome.isOutcomeUnknown) {
      return 'Outcome unknown';
    }
    if (outcome.isKnownNotToHaveHappened) {
      return 'Not reported';
    }
    return 'Reported';
  }
}

/// The big number and its ring, ticking down.
class _CountdownRing extends StatelessWidget {
  const _CountdownRing({required this.seconds, required this.fraction});

  final int seconds;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Center(
      child: SizedBox(
        width: 168,
        height: 168,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: fraction,
                strokeWidth: 10,
                backgroundColor: colors.onErrorContainer.withValues(alpha: 0.2),
                valueColor: AlwaysStoppedAnimation<Color>(colors.error),
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '$seconds',
                  style: theme.textTheme.displayMedium?.copyWith(
                    color: colors.onErrorContainer,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                Text(
                  'seconds',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The "this is a rehearsal" banner, shown only for a simulated impact.
class _SimulationBanner extends StatelessWidget {
  const _SimulationBanner();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.error, width: 2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.science_outlined,
            size: 20,
            color: theme.colorScheme.error,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Test run. Nothing is sent, no contact is messaged and no call '
              'is placed, whichever button you press.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
