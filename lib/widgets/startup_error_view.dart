import 'package:flutter/material.dart';

/// Shown when a startup step fails and the user's only useful action is to try
/// again.
///
/// Kept as its own widget because later phases reuse the same shape for other
/// blocking failures (for example "the backend cannot be reached").
class StartupErrorView extends StatelessWidget {
  const StartupErrorView({
    super.key,
    required this.title,
    required this.message,
    required this.onRetry,
  });

  /// Short headline, e.g. `Startup problem`.
  final String title;

  /// Plain-language explanation of what went wrong.
  final String message;

  /// Invoked when the user taps `Try again`.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.error_outline,
          size: 56,
          color: theme.colorScheme.error,
        ),
        const SizedBox(height: 20),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          message,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 28),
        FilledButton(
          onPressed: onRetry,
          child: const Text('Try again'),
        ),
      ],
    );
  }
}
