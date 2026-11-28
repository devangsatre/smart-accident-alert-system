import 'package:flutter/material.dart';

import 'app_logo.dart';

/// The page frame shared by the login and register screens.
///
/// Both screens are the same shape - app identity, a heading, a one-line
/// explanation, then a form - so the layout lives here once. That keeps each
/// screen to its own fields and its own submit logic.
///
/// The content scrolls and is capped at [_maxContentWidth] so the form stays
/// readable on a tablet instead of stretching edge to edge.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  static const double _maxContentWidth = 440;

  /// Heading, for example `Sign in`.
  final String title;

  /// One sentence explaining what the form is for.
  final String subtitle;

  /// The form itself.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxContentWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: AppLogo(iconSize: 56)),
                  const SizedBox(height: 36),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 28),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
