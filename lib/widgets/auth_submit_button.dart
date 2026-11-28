import 'package:flutter/material.dart';

/// The primary action on the login and register forms.
///
/// While [isBusy] is true it shows a spinner and takes no taps, which is what
/// stops a slow login from being submitted twice by an impatient double tap.
/// The caller owns the loading state; this widget only renders it.
class AuthSubmitButton extends StatelessWidget {
  const AuthSubmitButton({
    super.key,
    required this.label,
    required this.isBusy,
    required this.onPressed,
  });

  /// Text shown when idle, for example `Sign in`.
  final String label;

  /// True while the request is in flight.
  final bool isBusy;

  /// Invoked on tap. Ignored while [isBusy].
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return FilledButton(
      // A null callback is what actually disables the button, so a busy button
      // cannot be tapped or reached by keyboard.
      onPressed: isBusy ? null : onPressed,
      child: isBusy
          ? SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                // The disabled button keeps the theme's muted foreground, so
                // the spinner uses the same colour to stay legible.
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          : Text(label),
    );
  }
}
