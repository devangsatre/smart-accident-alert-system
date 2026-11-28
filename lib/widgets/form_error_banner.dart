import 'package:flutter/material.dart';

/// Shows why a form submission failed, above the fields it refers to.
///
/// Used by both the login and register screens so a backend rejection - a
/// wrong password, an email already taken - looks the same everywhere.
///
/// Renders nothing when [message] is null, which lets the screens keep the
/// banner in their tree unconditionally and just clear the message.
class FormErrorBanner extends StatelessWidget {
  const FormErrorBanner({super.key, required this.message});

  /// Plain-language failure text, or null when there is nothing to report.
  final String? message;

  @override
  Widget build(BuildContext context) {
    final String? text = message;
    if (text == null || text.isEmpty) {
      return const SizedBox.shrink();
    }

    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.error_outline,
            size: 20,
            color: colors.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
